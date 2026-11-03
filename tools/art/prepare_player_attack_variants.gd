extends SceneTree

## Local asset preparation, not a combat simulation. Retains the supplied source
## frames; only Wrath's black-background clip gets a separate transparent copy.
const MEASURE := preload("res://tools/art/enemy_frame_measurement.gd")
const ROOT := "res://graphics/units/player/new_anim/"
const CLIPS := [
	["res://graphics/units/player/hero/Wrath", "attack_2", "wrath/attack_2_alpha", "wrath/attack_2"],
	["res://graphics/units/player/hero/Wrath", "attack_3", "wrath/attack_3", ""],
	["res://graphics/units/player/hero/Pride", "attack", "pride/attack", ""],
	["res://graphics/units/player/hero/Pride", "attack_2", "pride/attack_2", ""],
	["res://graphics/units/player/units/militia", "attack_2", "militia/attack_2", ""],
	["res://graphics/units/player/units/militia", "attack_3", "militia/attack_3", ""],
]


func _initialize() -> void:
	call_deferred("_prepare")


func _prepare() -> void:
	var sizes: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://combat/unit_visible_sizes.json"))
	var offsets := {}
	var scales := {}
	for clip in CLIPS:
		var directory: String = clip[0]
		var animation: String = clip[1]
		var output_directory: String = ROOT + clip[2]
		var source_directory: String = ROOT + (clip[3] if not clip[3].is_empty() else clip[2])
		if not clip[3].is_empty():
			DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(output_directory))
		var images: Array[Image] = []
		var heights: Array[float] = []
		for frame in 24:
			var image := Image.load_from_file(ProjectSettings.globalize_path("%s/frame_%04d.png" % [source_directory, frame]))
			if image == null or image.is_empty():
				push_error("Missing source attack frame: %s / %d" % [source_directory, frame])
				quit(1)
				return
			image.convert(Image.FORMAT_RGBA8)
			if not clip[3].is_empty():
				image = _remove_black_background(image)
				image.save_png("%s/frame_%04d.png" % [output_directory, frame])
			images.append(image)
			heights.append(_visible_height(image))
		# Frame 0 is a lowered-weapon neutral pose in all supplied clips. Measure
		# body scale there, so raised axes, spear tips and spell flares cannot resize it.
		var body_height := heights[0]
		var neutral := MEASURE.body_anchor(images[0], body_height)
		var anchors: Array[Vector2] = []
		for image in images:
			var left := maxi(0, floori(neutral.x - body_height * 0.6))
			var right := mini(image.get_width(), ceili(neutral.x + body_height * 0.6))
			var body := image.get_region(Rect2i(left, 0, right - left, image.get_height()))
			anchors.append(MEASURE.body_anchor(body, body_height) + Vector2(left, 0))
		var measured_offsets := []
		var measured_anchors := []
		for frame in images.size():
			var anchor := anchors[frame]
			if frame > 0 and frame < anchors.size() - 1:
				anchor = anchors[frame - 1] * 0.25 + anchor * 0.5 + anchors[frame + 1] * 0.25
			var offset := Vector2(images[frame].get_size()) * 0.5 - anchor
			measured_offsets.append([offset.x, offset.y])
			measured_anchors.append([anchor.x, anchor.y])
		if not offsets.has(directory):
			offsets[directory] = {}
			scales[directory] = {}
		offsets[directory][animation] = measured_offsets
		offsets[directory][animation + "_anchor"] = measured_anchors
		scales[directory][animation] = float(sizes[directory].move) / body_height
		heights.sort()
		sizes[directory][animation] = heights[heights.size() / 2]
		print("Prepared %s / %s: 24 frames, neutral height %.1f, scale %.4f, feet %s" % [directory.get_file(), animation, body_height, scales[directory][animation], neutral])
	_write_json("res://combat/attack_variant_frame_offsets.json", offsets)
	_write_json("res://combat/attack_variant_scales.json", scales)
	_write_json("res://combat/unit_visible_sizes.json", sizes)
	quit()


func _visible_height(image: Image) -> float:
	var top := image.get_height()
	var bottom := -1
	for y in image.get_height():
		var solid := 0
		for x in range(0, image.get_width(), 2):
			if image.get_pixel(x, y).a >= 0.5:
				solid += 1
				if solid >= 2:
					top = mini(top, y)
					bottom = y
					break
	return float(maxi(1, bottom - top + 1))


## Edge-connected black matte. A one-pixel contour barrier keeps solid black
## costume interiors opaque instead of globally making every black pixel vanish.
func _remove_black_background(image: Image) -> Image:
	var width := image.get_width()
	var height := image.get_height()
	var pixels := image.get_data()
	var contour := BitMap.new()
	contour.create(image.get_size())
	for index in width * height:
		var offset := index * 4
		if maxi(pixels[offset], maxi(pixels[offset + 1], pixels[offset + 2])) > 8:
			contour.set_bit(index % width, index / width, true)
	contour.grow_mask(1, Rect2i(0, 0, width, height))
	var exterior := PackedByteArray()
	exterior.resize(width * height)
	var queue := PackedInt32Array()
	queue.resize(width * height)
	var tail := 0
	for y in height:
		for x in ([0, width - 1] if y > 0 and y < height - 1 else range(width)):
			var index: int = y * width + x
			if exterior[index] == 0 and not contour.get_bit(x, y):
				exterior[index] = 1
				queue[tail] = index
				tail += 1
	var head := 0
	while head < tail:
		var index := queue[head]
		head += 1
		var x := index % width
		var y := index / width
		for next in [index - width if y > 0 else -1, index + width if y < height - 1 else -1,
			index - 1 if x > 0 else -1, index + 1 if x < width - 1 else -1]:
			if next >= 0 and exterior[next] == 0 and not contour.get_bit(next % width, next / width):
				exterior[next] = 1
				queue[tail] = next
				tail += 1
	for index in width * height:
		pixels[index * 4 + 3] = 0 if exterior[index] else 255
	return Image.create_from_data(width, height, false, Image.FORMAT_RGBA8, pixels)


func _write_json(path: String, data: Dictionary) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(JSON.stringify(data, "\t") + "\n")
