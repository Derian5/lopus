extends SceneTree

const WEATHER := preload("res://combat/vfx/battlefield_atmosphere.gd")
const SESSION := preload("res://combat/combat_session.tscn")
var failures := 0

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var viewport := SubViewport.new()
	viewport.size = Vector2i(480, 270)
	viewport.world_2d = World2D.new()
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(viewport)
	var background := ColorRect.new()
	background.color = Color(0.12, 0.11, 0.1)
	background.size = viewport.size
	viewport.add_child(background)
	var weather := WEATHER.new()
	viewport.add_child(weather)
	weather.layout(Vector2(viewport.size))
	_check(weather.snow_layers.size() == 3, "Combat has three depth layers of black snow.")
	_check(weather.fog.size == Vector2(viewport.size) and weather.fog.position == Vector2.ZERO, "Fog coordinates use the whole arena, matching the reference line.")
	_check(weather.fog.z_index > CombatSession.FOREGROUND_Z and weather.fog.z_index < 100, "Foreground fog covers scenery and bodies but stays under overhead indicators.")
	for snow: CPUParticles2D in weather.snow_layers:
		_check(snow.texture == WEATHER.snow_texture() and snow.self_modulate.get_luminance() < 0.1, "The snowfall uses a shared dark, irregular flake texture.")
		_check(snow.initial_velocity_min > 0.0 and snow.direction.y > 0.0 and snow.preprocess >= snow.lifetime, "Flakes fall down and already populate the arena on entry.")
	var snow := weather.snow_layers[-1] as CPUParticles2D
	var old_lifetime := snow.lifetime
	weather.layout(Vector2(720, 450))
	_check(weather.fog.size == Vector2(720, 450) and snow.lifetime > old_lifetime and snow.emission_rect_extents.x > 360, "Weather adapts to taller and wider arenas.")
	weather.layout(Vector2(viewport.size))
	var material := weather.fog.material as ShaderMaterial
	weather.set_process(false)
	var time_before: float = weather.weather_time
	weather._process(0.25)
	_check(is_equal_approx(weather.weather_time, time_before + 0.25) and is_equal_approx(material.get_shader_parameter("weather_time"), weather.weather_time), "Fog animation follows presentation time rather than an unpausable shader clock.")
	weather.grade.hide()
	weather.embers.hide()
	for layer: CPUParticles2D in weather.snow_layers:
		layer.hide()
	var hud := ColorRect.new()
	hud.color = Color(0.2, 0.9, 0.35)
	hud.position = Vector2(235, 230)
	hud.size = Vector2(10, 8)
	hud.z_index = 100
	viewport.add_child(hud)
	if DisplayServer.get_name() != "headless":
		await process_frame
		await RenderingServer.frame_post_draw
		var image := viewport.get_texture().get_image()
		var above := _row_light(image, 40)
		var transition := _row_light(image, 108)
		var lower := _row_light(image, 220)
		_check(absf(above - background.color.get_luminance()) < 0.025, "Fog disappears above the soft upper transition.")
		_check(lower - above > 0.1 and transition > above + 0.01 and transition < lower, "The lower half has visible translucent fog, with a gradual fade above the reference line.")
		_check(absf(_row_light(image, 132) - _row_light(image, 131)) < 0.025, "The reference line does not become a hard horizontal seam.")
		var hud_pixel := image.get_pixel(240, 234)
		_check(Vector3(hud_pixel.r - hud.color.r, hud_pixel.g - hud.color.g, hud_pixel.b - hud.color.b).length() < 0.02, "Overhead/UI probes remain unoccluded by foreground fog.")
		print("Weather rendered luminance: upper=%.3f fade=%.3f lower=%.3f" % [above, transition, lower])
		var spread := _row_spread(image, 220)
		_check(spread > 0.08, "Fog has visibly dense banks and clearer openings at the same depth.")
		weather._process(3.0)
		await process_frame
		await RenderingServer.frame_post_draw
		var moved := viewport.get_texture().get_image()
		var movement := _fog_difference(image, moved)
		_check(movement > 0.01, "Fog banks flow to different places as presentation time advances.")
		var frozen_time: float = weather.weather_time
		await process_frame
		await RenderingServer.frame_post_draw
		var frozen := viewport.get_texture().get_image()
		_check(is_equal_approx(weather.weather_time, frozen_time) and _fog_difference(moved, frozen) < 0.001, "Stopped presentation freezes fog shapes, rather than leaving shader TIME running.")
		print("Fog bank contrast: %.3f; flowing-pixel change: %.3f" % [spread, movement])
		weather.fog.hide()
		for layer: CPUParticles2D in weather.snow_layers:
			layer.show()
		await create_timer(0.15).timeout
		await RenderingServer.frame_post_draw
		image = viewport.get_texture().get_image()
		var dark_pixels := 0
		for y in range(20, 220):
			for x in range(20, 460):
				if image.get_pixel(x, y).get_luminance() < background.color.get_luminance() - 0.045:
					dark_pixels += 1
		_check(dark_pixels > 40, "Rendered black flakes are visible throughout the arena, not only configured as emitters.")
		print("Weather rendered dark-flake pixels: ", dark_pixels)
	var menu := WEATHER.new()
	menu.with_grade = false
	viewport.add_child(menu)
	menu.layout(Vector2(viewport.size))
	_check(menu.snow_layers.is_empty() and menu.grade == null and menu.fog.z_index == 0, "Menu backdrops keep their existing lighter atmosphere profile and tree-order layers.")
	_check(menu.fog.material != material, "Battle and menu fog settings are independent.")
	viewport.free()
	var session: CombatSession = SESSION.instantiate()
	session.vfx_enabled = false
	root.add_child(session)
	_check(session.atmosphere == null, "Balance Lab / VFX-off does not create snow or fog.")
	session.free()
	await process_frame
	if failures == 0:
		print("Battlefield weather tests passed: layered black snow, soft foreground fog, resize, HUD layering, menu isolation and VFX opt-out.")
	quit(1 if failures else 0)

func _row_light(image: Image, y: int) -> float:
	var total := 0.0
	for x in range(30, image.get_width() - 30, 6):
		total += image.get_pixel(x, y).get_luminance()
	return total / float(range(30, image.get_width() - 30, 6).size())

func _row_spread(image: Image, y: int) -> float:
	var low := 1.0
	var high := 0.0
	for x in range(30, image.get_width() - 30, 6):
		var light := image.get_pixel(x, y).get_luminance()
		low = minf(low, light)
		high = maxf(high, light)
	return high - low

func _fog_difference(before: Image, after: Image) -> float:
	var difference := 0.0
	var count := 0
	for y in range(150, 220, 6):
		for x in range(30, before.get_width() - 30, 6):
			difference += absf(before.get_pixel(x, y).get_luminance() - after.get_pixel(x, y).get_luminance())
			count += 1
	return difference / float(count)

func _check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error(message)
