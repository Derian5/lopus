class_name EncounterPortrait
extends Control

## The enemy line-up at the top of an Encounter card: the first walk frame of each
## enemy type standing on dark ground, facing the player's army, the leader (boss or
## heaviest) in front and in the middle. Concealed forces are black silhouettes.
## Enemies without animation frames stand as their medallion.

const LANDSCAPE := preload("res://graphics/battleground.png")
const MAX_FIGURES := 5
const FIGURE_HEIGHT := 128.0

var figures: Array[Dictionary] = []
var concealed := false
var accent := Color(0.8, 0.6, 0.3)
var hovered := false


func setup(enemy_ids: Array[StringName], is_concealed: bool, accent_color: Color) -> void:
	concealed = is_concealed
	accent = accent_color
	custom_minimum_size = Vector2(0.0, 176.0)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip_contents = true
	var registry := (Engine.get_main_loop() as SceneTree).root.get_node_or_null("ContentRegistry")
	var counts := {}
	var order: Array[StringName] = []
	for enemy_id in enemy_ids:
		if not counts.has(enemy_id):
			order.append(enemy_id)
		counts[enemy_id] = int(counts.get(enemy_id, 0)) + 1
	var entries: Array[Dictionary] = []
	for enemy_id in order:
		var definition := registry.get_definition(enemy_id, false) as EnemyDefinition if registry != null else null
		var entry := {"definition": definition, "count": counts[enemy_id], "rank": _rank(definition, counts[enemy_id])}
		entry.merge(portrait_for(enemy_id))
		entries.append(entry)
	entries.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.rank > b.rank)
	entries = entries.slice(0, MAX_FIGURES)
	# Leader in the middle, the others alternating to its sides, smaller behind.
	figures.clear()
	var arranged: Array[Dictionary] = []
	for index in entries.size():
		if index % 2 == 0:
			arranged.push_back(entries[index])
		else:
			arranged.push_front(entries[index])
	figures = arranged
	queue_redraw()


func _rank(definition: EnemyDefinition, count: int) -> float:
	if definition == null:
		return 0.0
	var rank := float(count) * 0.1
	if definition is BossDefinition:
		rank += 100.0
	if definition.tags.has(&"elite"):
		rank += 20.0
	if definition.tags.has(&"heavy") or definition.tags.has(&"ogre"):
		rank += 10.0
	return rank


## The first walk frame of an enemy's animation, cropped to the visible figure.
static func portrait_for(definition_id: StringName) -> Dictionary:
	var frame := UnitPortrait.frame_for(definition_id)
	if frame.is_empty():
		return {}
	var atlas := frame.texture as AtlasTexture
	return {"texture": atlas.atlas, "region": atlas.region}


func _draw() -> void:
	var ground_y := size.y - 22.0
	# Dusk sky fading into the ground, tinted with the threat colour.
	var bands := 32
	for band in bands:
		var t := float(band) / bands
		var sky := Color(0.05, 0.035, 0.03).lerp(Color(accent.darkened(0.7), 1.0), t * 0.6)
		draw_rect(Rect2(0.0, size.y * t, size.x, size.y / bands + 1.0), sky)
	# Keep the distant skyline behind the figures, above the count strip.
	var source := LANDSCAPE.get_size()
	var crop_height := minf(source.y, source.x * ground_y / maxf(size.x, 1.0))
	draw_texture_rect_region(LANDSCAPE, Rect2(0, 0, size.x, ground_y), Rect2(0, 0, source.x, crop_height), Color(0.9, 0.84, 0.78, 0.5))
	draw_rect(Rect2(0.0, ground_y - 6.0, size.x, size.y - ground_y + 6.0), Color(0.04, 0.03, 0.025, 0.9))
	var horizon := Color(accent, 0.25)
	draw_line(Vector2(0.0, ground_y - 6.0), Vector2(size.x, ground_y - 6.0), horizon, 1.0)
	if figures.is_empty():
		return
	var count := figures.size()
	var spacing := minf(size.x / (count + 0.6), 148.0)
	var middle := (count - 1) * 0.5
	var leader_index := int(floor(middle + 0.5)) if count % 2 == 1 else int(middle) + 1
	for pass_index in 2:
		for index in count:
			# Back row first (the sides), the leader last so it overlaps them.
			var is_front := index == leader_index
			if (pass_index == 0) == is_front:
				continue
			var entry: Dictionary = figures[index]
			var x := size.x * 0.5 + (index - middle) * spacing
			var scale := 1.0 if is_front else 0.86
			var definition := entry.get("definition") as EnemyDefinition
			if definition != null and (definition.tags.has(&"ogre") or definition is BossDefinition):
				scale *= 1.12
			var feet := Vector2(x, ground_y + (4.0 if is_front else -2.0))
			_draw_shadow(feet, 34.0 * scale)
			if entry.has("texture"):
				var region: Rect2 = entry.region
				var height := FIGURE_HEIGHT * scale
				var width := region.size.x * height / region.size.y
				var tint := Color(0.0, 0.0, 0.0, 0.92) if concealed else (Color.WHITE if is_front else Color(0.92, 0.89, 0.86))
				# Enemies face the player's army on the left: mirror around the feet.
				draw_set_transform(feet, 0.0, Vector2(-1.0, 1.0))
				draw_texture_rect_region(entry.texture, Rect2(-width * 0.5, -height, width, height), region, tint)
				draw_set_transform(Vector2.ZERO)
			else:
				_draw_medallion(feet, scale, definition)
			if not concealed and int(entry.count) > 1:
				_draw_count(Vector2(x + 34.0 * scale, feet.y - 4.0), int(entry.count))
	if concealed:
		var font := get_theme_default_font()
		draw_string(font, Vector2(0.0, size.y * 0.5 + 18.0), "?", HORIZONTAL_ALIGNMENT_CENTER, size.x, 54, Color(accent.lightened(0.3), 0.8))
	# Soft fade into the card at the sides.
	for step in 6:
		var w := 6.0 + step * 6.0
		var shade := Color(0.03, 0.025, 0.02, 0.16)
		draw_rect(Rect2(0.0, 0.0, w, size.y), shade)
		draw_rect(Rect2(size.x - w, 0.0, w, size.y), shade)
	draw_rect(Rect2(Vector2.ZERO, size), Color(accent, 0.35), false, 1.0)


func _draw_shadow(feet: Vector2, radius: float) -> void:
	draw_set_transform(feet, 0.0, Vector2(1.0, 0.28))
	for step in 4:
		draw_circle(Vector2.ZERO, radius * (1.0 - step * 0.2), Color(0, 0, 0, 0.16))
	draw_set_transform(Vector2.ZERO)


func _draw_medallion(feet: Vector2, scale: float, definition: EnemyDefinition) -> void:
	var radius := 34.0 * scale
	var center := feet - Vector2(0.0, radius + 20.0)
	var base := Color(0.3, 0.3, 0.3) if concealed or definition == null else definition.placeholder_color
	draw_circle(center, radius, Color(0.07, 0.05, 0.04))
	draw_circle(center, radius - 3.0, Color(base.darkened(0.5), 1.0))
	draw_arc(center, radius, 0.0, TAU, 40, UiStyle.BRONZE, 2.0, true)


func _draw_count(at: Vector2, amount: int) -> void:
	var font := get_theme_font(&"font", &"NumberLabel") if has_theme_font(&"font", &"NumberLabel") else get_theme_default_font()
	var text := "x%d" % amount
	var width := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 18).x
	var origin := at + Vector2(-width * 0.5, 0.0)
	draw_string_outline(font, origin, text, HORIZONTAL_ALIGNMENT_LEFT, -1, 18, 5, Color(0, 0, 0, 0.9))
	draw_string(font, origin, text, HORIZONTAL_ALIGNMENT_LEFT, -1, 18, UiStyle.GOLD)
