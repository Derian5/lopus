class_name UnitPortrait
extends Control

## A unit's first walk frame as a standing figure (Heroes, Soldiers by job, enemies),
## cropped to the visible figure and fitted to this control's height with the feet on
## the bottom edge. Chroma-key frames get the combat chroma-key shader. Returns
## nothing visible for units without animation frames (has_figure() is false).

## {animation_id: {texture: AtlasTexture, chroma: bool, despill_green: bool}}
static var cache := {}

var figure: TextureRect
var mirrored := false


static func animation_id_for(definition_id: StringName, job_id: StringName = &"") -> StringName:
	if job_id != &"" and Combatant.UNIT_ANIMATION_CONFIGS.has(job_id):
		return job_id
	return definition_id


static func frame_for(animation_id: StringName) -> Dictionary:
	if cache.has(animation_id):
		return cache[animation_id]
	var result := {}
	var config: Dictionary = Combatant.UNIT_ANIMATION_CONFIGS.get(animation_id, {})
	if config.has("frame_directory"):
		var path := Combatant.animation_frame_path(config, &"move", 0)
		var texture := load(path) as Texture2D if ResourceLoader.exists(path) else null
		var image := texture.get_image() if texture != null else null
		if image != null and not image.is_empty():
			if image.is_compressed():
				image.decompress()
			var chroma := bool(config.get("chroma_key", false))
			var used := _figure_rect(image, chroma)
			if used.size.x > 4 and used.size.y > 4:
				var atlas := AtlasTexture.new()
				atlas.atlas = texture
				atlas.region = used
				result = {"texture": atlas, "chroma": chroma, "despill_green": bool(config.get("despill_green_edges", false))}
	cache[animation_id] = result
	return result


## Bounding box of the figure: opaque pixels, or for chroma-key frames pixels that are
## not the green screen (sampled every 3 pixels).
static func _figure_rect(image: Image, chroma: bool) -> Rect2:
	if not chroma:
		return Rect2(image.get_used_rect())
	var low := Vector2i(image.get_width(), image.get_height())
	var high := Vector2i(-1, -1)
	for y in range(0, image.get_height(), 3):
		for x in range(0, image.get_width(), 3):
			var color := image.get_pixel(x, y)
			if color.a < 0.5 or color.g - maxf(color.r, color.b) > 0.12:
				continue
			low = Vector2i(mini(low.x, x), mini(low.y, y))
			high = Vector2i(maxi(high.x, x), maxi(high.y, y))
	if high.x < 0:
		return Rect2()
	return Rect2(Vector2(low), Vector2(high - low + Vector2i(3, 3))).intersection(Rect2(Vector2.ZERO, Vector2(image.get_size())))


func setup(animation_id: StringName, face_left := false) -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	mirrored = face_left
	if figure != null:
		figure.queue_free()
		figure = null
	var frame := frame_for(animation_id)
	if frame.is_empty():
		return
	figure = TextureRect.new()
	figure.texture = frame.texture
	figure.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	figure.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT
	figure.flip_h = mirrored
	figure.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if frame.chroma:
		var material := ShaderMaterial.new()
		material.shader = Combatant.ALPHA_SPRITE_SHADER if frame.despill_green else Combatant.CHROMA_KEY_SHADER
		if frame.despill_green:
			material.set_shader_parameter("despill_green", true)
		figure.material = material
	add_child(figure)
	resized.connect(_layout)
	_layout()


func has_figure() -> bool:
	return figure != null


## Width the figure takes at the current height.
func figure_width() -> float:
	if figure == null:
		return 0.0
	var region := (figure.texture as AtlasTexture).region
	return region.size.x * size.y / maxf(region.size.y, 1.0)


func _layout() -> void:
	if figure == null:
		return
	var width := figure_width()
	figure.size = Vector2(width, size.y)
	figure.position = Vector2((size.x - width) * 0.5, 0.0)
