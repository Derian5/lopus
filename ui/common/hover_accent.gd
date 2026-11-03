class_name HoverAccent
extends Control

## Hover feedback for cards (presentation only): a soft shadow drops under the card
## (the "lift") and a few sparks fly off its corners when the pointer arrives. The card's
## own ornate frame provides the border glow. Buttons do not use it.
## Inside a container the accent is laid out at the content rect, so everything is
## drawn in the host's coordinates (offset by -position).

const SPARKS_PER_CORNER := 4
const SPARK_LIFE := 0.55

var host: Control
var color := Color(0.96, 0.77, 0.4)
var amount := 0.0
var hovered := false
var sparks: Array[Dictionary] = []
var shadow: Control
## Inset of the spark corners from the host's edges (ornate frames sit outside).
var inset := 2.0


static func attach(control: Control, accent := Color(0.96, 0.77, 0.4), border_inset := 2.0) -> HoverAccent:
	if control == null or DisplayServer.get_name() == "headless":
		return null
	var existing := control.get_node_or_null("HoverAccent") as HoverAccent
	if existing != null:
		existing.color = accent
		return existing
	var accent_node := HoverAccent.new()
	accent_node.name = "HoverAccent"
	accent_node.host = control
	accent_node.color = accent
	accent_node.inset = border_inset
	# Deferred: cards attach while they are still being built.
	control.add_child.call_deferred(accent_node)
	return accent_node


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	z_index = 1
	shadow = Control.new()
	shadow.name = "HoverShadow"
	shadow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	shadow.show_behind_parent = true
	shadow.draw.connect(_draw_shadow)
	host.add_child(shadow)
	host.mouse_entered.connect(_set_hovered.bind(true))
	host.mouse_exited.connect(_set_hovered.bind(false))
	set_process(false)


func _set_hovered(value: bool) -> void:
	hovered = value
	if value:
		_burst()
	set_process(true)


func _burst() -> void:
	var corners := [Vector2(inset, inset), Vector2(host.size.x - inset, inset), Vector2(inset, host.size.y - inset), host.size - Vector2(inset, inset)]
	for corner in corners:
		var outward: Vector2 = (corner - host.size * 0.5).normalized()
		for index in SPARKS_PER_CORNER:
			var direction := outward.rotated(randf_range(-0.7, 0.7))
			sparks.append({"position": corner, "velocity": direction * randf_range(40.0, 110.0), "age": 0.0, "life": randf_range(0.6, 1.0) * SPARK_LIFE})


func _process(delta: float) -> void:
	amount = move_toward(amount, 1.0 if hovered else 0.0, delta * (7.0 if hovered else 4.0))
	for spark in sparks:
		spark.age += delta
		spark.position += spark.velocity * delta
		spark.velocity *= 1.0 - minf(delta * 3.5, 0.9)
		spark.velocity.y += 60.0 * delta
	sparks = sparks.filter(func(spark: Dictionary) -> bool: return spark.age < spark.life)
	queue_redraw()
	shadow.queue_redraw()
	if amount <= 0.0 and sparks.is_empty():
		set_process(false)


func _draw() -> void:
	# Host coordinates: undo the container's content offset.
	draw_set_transform(-position)
	for spark in sparks:
		var t: float = spark.age / spark.life
		var alpha := 1.0 - t
		draw_circle(spark.position, 2.2 * (1.0 - t * 0.5), Color(color.lightened(0.3), alpha * 0.35))
		draw_circle(spark.position, 1.1, Color(1.0, 0.95, 0.8, alpha))
	draw_set_transform(Vector2.ZERO)


## The lift: a soft shadow below and a little offset, growing with the hover.
func _draw_shadow() -> void:
	if amount <= 0.0:
		return
	shadow.draw_set_transform(-shadow.position)
	for step in 5:
		var grow := 2.0 + step * 3.0
		var rect := Rect2(Vector2(0.0, 6.0 * amount), host.size).grow(grow)
		shadow.draw_rect(rect, Color(0, 0, 0, 0.07 * amount))
	shadow.draw_set_transform(Vector2.ZERO)
