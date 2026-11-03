extends Node2D
## Presentation-only pseudo-animation for instant moves. The simulation teleports a unit
## (leap slams, knockbacks, blinks); this node hides the real body for a moment and flies
## a copy of it from the old spot to the new one with an arc, squash and stretch, a lean,
## afterimages and dust. It never touches the unit's position or anything the simulation
## reads (projectile origins, visibility): only colours of the real visuals and its own
## nodes. Skipped entirely when CombatSession.vfx_enabled is false (Balance Lab, tests).
##   leap      the caster jumps (Cataclysmic Leap, Back-Line Leap): high arc, landing squash
##   knockback a hard shove: fast ease-out slide, low hop, lean back, smear and skid dust
##   nudge     a small hit knockback: a quick slide without effects
##   blink     a teleport: the body is drawn into a streak, a light line, then appears

const VFX := preload("res://combat/vfx/combat_vfx.gd")
const DURATION := {&"leap": 0.34, &"knockback": 0.3, &"nudge": 0.12, &"blink": 0.26}
const AFTERIMAGE_EVERY := 0.03
const AFTERIMAGE_LIFE := 0.2
const DUST_EVERY := 0.06

var session: CombatSession
var unit: Combatant
var kind: StringName
var from: Vector2
var delay := 0.0
var duration := 0.3
var height := 0.0
var lean := 0.0
var tint := Color.WHITE
var elapsed := 0.0
var ghost: AnimatedSprite2D
var afterimage_timer := 0.0
var dust_timer := 0.0
var saved := {}
var finished := false
var landed := false
## Light ribbon behind the flying body (leap, knockback): recent chest points.
var ribbon: Line2D
var ribbon_points: Array = []
const RIBBON_LIFE := 0.14


## Starts (or restarts) the pseudo-animation of `target` that has just been moved from
## `from_position` (session space) to its current position. Call through
## CombatSession.animate_displacement, which checks vfx_enabled.
func setup(target_session: CombatSession, target: Combatant, from_position: Vector2, move_kind: StringName, start_delay := 0.0, colour := Color.WHITE) -> bool:
	if target.unit_sprite == null or not target.unit_sprite.visible or target.unit_sprite.sprite_frames == null:
		return false
	var previous = target.get_meta(&"displacement_vfx") if target.has_meta(&"displacement_vfx") else null
	if is_instance_valid(previous):
		# A new shove while flying: continue from where the copy is drawn now.
		from_position = previous.current_ground()
		previous.finish()
	session = target_session
	unit = target
	kind = move_kind
	from = from_position
	delay = start_delay
	duration = float(DURATION.get(move_kind, 0.3))
	tint = colour
	var distance := from_position.distance_to(target.position)
	match move_kind:
		&"leap":
			height = clampf(distance * 0.45, 70.0, 220.0)
		&"knockback":
			height = clampf(distance * 0.22, 10.0, 46.0)
			lean = deg_to_rad(20.0) * (1.0 if target.position.x >= from_position.x else -1.0)
		&"nudge":
			lean = deg_to_rad(6.0) * (1.0 if target.position.x >= from_position.x else -1.0)
	target_session.get_node("Units").add_child(self)
	_begin()
	return true


func _begin() -> void:
	name = "Displacement_%s" % kind
	unit.set_meta(&"displacement_vfx", self)
	# Hide the real body (colour only; visibility is read by the simulation).
	saved = {
		"sprite": unit.unit_sprite.self_modulate,
		"overhead": unit.overhead.modulate,
		"shadow": unit.ground_shadow.self_modulate if unit.ground_shadow != null else Color.WHITE,
		"status": unit.status_vfx.modulate if unit.status_vfx != null else Color.WHITE,
	}
	_set_real_alpha(0.0)
	ghost = AnimatedSprite2D.new()
	ghost.name = "Ghost"
	add_child(ghost)
	position = from
	_sync_ghost(0.0, Vector2.ONE, 0.0)
	if kind == &"knockback":
		_dust(from, 0.9)
		VFX.flash_light(session.light_layer, from + unit.feet_offset(), Color(1.0, 0.9, 0.75), 0.7, 1.2, 0.2)
		# The blow itself: a heavy burst where the body was struck.
		VFX.spawn(session.get_node("Effects"), &"hit_heavy", from + unit.feet_offset() - Vector2(0.0, unit.visual_height() * 0.5), 0.55, Color.WHITE, (unit.position - from).angle(), VFX.IMPACT_Z, true)
	elif kind == &"leap":
		_dust(from, 1.1)
		# Take-off: the ground cracks under the jump.
		VFX.spawn(session.get_node("Effects"), &"slam_dust", from + unit.feet_offset(), 0.45, Color.WHITE, 0.0, VFX.GROUND_Z, true)
		VFX.flash_light(session.light_layer, from + unit.feet_offset(), tint, 0.8, 1.4, 0.3)
	if kind in [&"leap", &"knockback"]:
		ribbon = Line2D.new()
		ribbon.name = "MotionRibbon"
		ribbon.width = 34.0 if kind == &"leap" else 26.0
		ribbon.width_curve = Curve.new()
		ribbon.width_curve.add_point(Vector2(0.0, 0.0))
		ribbon.width_curve.add_point(Vector2(1.0, 1.0))
		var colour := tint if kind == &"leap" else Color(1.0, 0.9, 0.75)
		var gradient := Gradient.new()
		gradient.set_color(0, Color(colour.r, colour.g, colour.b, 0.0))
		gradient.set_color(1, Color(colour.r, colour.g, colour.b, 0.55))
		ribbon.gradient = gradient
		ribbon.joint_mode = Line2D.LINE_JOINT_ROUND
		ribbon.material = VFX.material_for(&"magic_burst")
		ribbon.z_index = VFX.IMPACT_Z - 3
		session.get_node("Effects").add_child(ribbon)
	elif kind == &"blink":
		_blink_streak()
	queue_redraw()


func _process(delta: float) -> void:
	if finished:
		return
	if not is_instance_valid(unit) or not is_instance_valid(session):
		finish()
		return
	elapsed += delta
	var u := clampf((elapsed - delay) / duration, 0.0, 1.0)
	var to := unit.position
	var ground := from
	var lift := 0.0
	var squash := Vector2.ONE
	var rotation_now := 0.0
	var alpha := 1.0
	var bright := 0.0
	match kind:
		&"leap":
			var e := u * u * (3.0 - 2.0 * u)
			ground = from.lerp(to, e)
			lift = 4.0 * height * u * (1.0 - u)
			if u < 0.18:
				squash = Vector2(0.86, 1.18)
			elif u > 0.92 and u < 1.0:
				squash = Vector2(1.16, 0.84)
			rotation_now = deg_to_rad(10.0) * signf(to.x - from.x) * (0.5 - u) * 2.0
		&"knockback", &"nudge":
			var e := 1.0 - pow(1.0 - u, 3.0)
			ground = from.lerp(to, e)
			lift = 4.0 * height * e * (1.0 - e)
			rotation_now = lean * sin(PI * minf(u * 1.3, 1.0))
			var since := elapsed - delay
			bright = clampf(1.0 - since / 0.1, 0.0, 1.0) if since >= 0.0 and kind == &"knockback" else 0.0
			if u > 0.85 and u < 1.0:
				squash = Vector2(1.08, 0.93)
		&"blink":
			if u < 0.4:
				var k := u / 0.4
				ground = from
				squash = Vector2(lerpf(1.0, 0.06, k), lerpf(1.0, 1.5, k))
				alpha = 1.0 - k * 0.6
				bright = k
			elif u < 0.6:
				ground = to
				alpha = 0.0
			else:
				var k := (u - 0.6) / 0.4
				ground = to
				squash = Vector2(lerpf(0.06, 1.0, k), lerpf(1.5, 1.0, k))
				alpha = k
				bright = 1.0 - k
	position = ground
	_sync_ghost(lift, squash, rotation_now)
	ghost.modulate = unit.unit_sprite.modulate * Color(1.0 + 1.6 * bright, 1.0 + 1.5 * bright, 1.0 + 1.3 * bright, alpha)
	var moving := u > 0.0 and u < 1.0
	_update_ribbon(ground + unit.feet_offset() - Vector2(0.0, lift + unit.visual_height() * 0.5), moving)
	if moving and kind in [&"leap", &"knockback", &"blink"]:
		afterimage_timer -= delta
		if afterimage_timer <= 0.0 and alpha > 0.05:
			afterimage_timer = AFTERIMAGE_EVERY
			_afterimage()
	if moving and kind == &"knockback":
		dust_timer -= delta
		if dust_timer <= 0.0 and lift < 8.0:
			dust_timer = DUST_EVERY
			_dust(ground, 0.55)
	if u >= 1.0:
		if not landed:
			landed = true
			if kind == &"leap":
				_dust(to, 1.3)
			elif kind == &"knockback":
				_dust(to, 0.8)
			elif kind == &"blink":
				VFX.flash_light(session.light_layer, to + unit.feet_offset() - Vector2(0.0, 30.0), tint, 0.9, 1.4, 0.25)
		finish()
	queue_redraw()


## Shadow on the ground under the flying copy (the real shadow is hidden meanwhile).
func _draw() -> void:
	if finished or not is_instance_valid(unit) or unit.ground_shadow == null:
		return
	var u := clampf((elapsed - delay) / duration, 0.0, 1.0)
	var lift := 4.0 * height * u * (1.0 - u) if kind == &"leap" else 0.0
	var shrink := clampf(1.0 - lift / 260.0, 0.45, 1.0)
	var size: Vector2 = unit.ground_shadow.scale * 128.0 * shrink
	var centre := unit.feet_offset()
	var points := PackedVector2Array()
	for i in 24:
		var a := TAU * i / 24.0
		points.append(centre + Vector2(cos(a) * size.x * 0.5, sin(a) * size.y * 0.5))
	draw_colored_polygon(points, Color(0.0, 0.0, 0.0, 0.35 * shrink))


func _update_ribbon(chest: Vector2, moving: bool) -> void:
	if ribbon == null or not is_instance_valid(ribbon):
		return
	if moving:
		ribbon_points.append([elapsed, chest])
	while not ribbon_points.is_empty() and elapsed - float(ribbon_points[0][0]) > RIBBON_LIFE:
		ribbon_points.pop_front()
	var points := PackedVector2Array()
	for entry in ribbon_points:
		points.append(entry[1])
	ribbon.points = points


func current_ground() -> Vector2:
	return position


func finish() -> void:
	if finished:
		return
	finished = true
	if ribbon != null and is_instance_valid(ribbon):
		var fade := ribbon.create_tween()
		fade.tween_property(ribbon, "modulate:a", 0.0, 0.16)
		fade.tween_callback(ribbon.queue_free)
	if is_instance_valid(unit):
		_set_real_alpha(1.0)
		if unit.get_meta(&"displacement_vfx", null) == self:
			unit.remove_meta(&"displacement_vfx")
	queue_free()


func _set_real_alpha(alpha: float) -> void:
	if alpha >= 1.0:
		unit.unit_sprite.self_modulate = saved.get("sprite", Color.WHITE)
		unit.overhead.modulate = saved.get("overhead", Color.WHITE)
		if unit.ground_shadow != null:
			unit.ground_shadow.self_modulate = saved.get("shadow", Color.WHITE)
		if unit.status_vfx != null:
			unit.status_vfx.modulate = saved.get("status", Color.WHITE)
		return
	unit.unit_sprite.self_modulate.a = alpha
	unit.overhead.modulate.a = alpha
	if unit.ground_shadow != null:
		unit.ground_shadow.self_modulate.a = alpha
	if unit.status_vfx != null:
		unit.status_vfx.modulate.a = alpha


## Mirrors the real sprite (animation, frame, facing, scale, material) on the copy.
func _sync_ghost(lift: float, squash: Vector2, rot: float) -> void:
	var real := unit.unit_sprite
	if ghost.sprite_frames != real.sprite_frames:
		ghost.sprite_frames = real.sprite_frames
	if ghost.animation != real.animation:
		ghost.animation = real.animation
	ghost.frame = real.frame
	ghost.pause()
	ghost.flip_h = real.flip_h
	ghost.centered = real.centered
	ghost.offset = real.offset
	ghost.material = real.material
	# Squash and lean around the feet, not the sprite centre.
	var feet := unit.feet_offset()
	var local := real.position - feet
	var basis := Transform2D(rot, squash, 0.0, Vector2.ZERO)
	ghost.position = feet + basis * local + Vector2(0.0, -lift)
	ghost.rotation = rot
	ghost.scale = real.scale * squash


func _afterimage() -> void:
	var copy := AnimatedSprite2D.new()
	copy.sprite_frames = ghost.sprite_frames
	copy.animation = ghost.animation
	copy.frame = ghost.frame
	copy.pause()
	copy.flip_h = ghost.flip_h
	copy.centered = ghost.centered
	copy.offset = ghost.offset
	copy.material = ghost.material
	copy.position = position + ghost.position
	copy.rotation = ghost.rotation
	copy.scale = ghost.scale
	copy.z_index = -1
	var trail := tint if kind != &"knockback" else Color(1.0, 0.86, 0.72)
	copy.modulate = Color(trail.r, trail.g, trail.b, 0.5)
	get_parent().add_child(copy)
	var tween := copy.create_tween()
	tween.tween_property(copy, "modulate:a", 0.0, AFTERIMAGE_LIFE)
	tween.tween_callback(copy.queue_free)


func _dust(at_position: Vector2, size: float) -> void:
	var effects := session.get_node("Effects")
	VFX.spawn(effects, &"walk_dust", at_position + unit.feet_offset() - Vector2(0.0, 20.0 * size), size, Color.WHITE, 0.0, VFX.GROUND_Z + 1, true)


## The teleport's light: a thin bright line from the old spot to the new one that fades.
func _blink_streak() -> void:
	var line := Line2D.new()
	line.width = 10.0
	line.default_color = Color(tint.r, tint.g, tint.b, 0.85)
	line.begin_cap_mode = Line2D.LINE_CAP_ROUND
	line.end_cap_mode = Line2D.LINE_CAP_ROUND
	line.material = VFX.material_for(&"magic_burst")
	var lift := Vector2(0.0, -unit.visual_height() * 0.45)
	line.points = PackedVector2Array([from + unit.feet_offset() + lift, unit.position + unit.feet_offset() + lift])
	line.z_index = VFX.IMPACT_Z
	session.get_node("Effects").add_child(line)
	var tween := line.create_tween()
	tween.set_parallel(true)
	tween.tween_property(line, "width", 1.0, 0.28)
	tween.tween_property(line, "modulate:a", 0.0, 0.28)
	tween.chain().tween_callback(line.queue_free)
