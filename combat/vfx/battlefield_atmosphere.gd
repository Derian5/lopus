extends Node2D

## Battlefield mood layers (presentation only, created by CombatSession with the
## scenery): foreground fog, layered black snow, rare rising embers and a colour
## grade. Menu backdrops retain their lighter ground haze and ash profile.
## The arena node owns the size; call layout(size) on resize.

const FOG_Z := 84
const ASH_Z := 88
const GRADE_Z := 95
const FOREGROUND_FOG_Z := 92
const BLACK_SNOW_Z := [78, 93, 94]
const BLACK_SNOW_COUNTS := [220, 140, 80]
const BLACK_SNOW_SPEEDS := [Vector2(24, 38), Vector2(42, 64), Vector2(72, 108)]
const BLACK_SNOW_SCALES := [Vector2(0.055, 0.1), Vector2(0.12, 0.23), Vector2(0.23, 0.5)]
## Resource constant is discovered and GPU-warmed by StartupAssets's resource graph.
const FOREGROUND_FOG_MATERIAL := preload("res://combat/vfx/foreground_fog.tres")

## Colour grade: warm highlights, cooler shadows, slightly lower saturation and a bit
## more contrast. Tune per location by changing these values.
const GRADE_SATURATION := 0.9
const GRADE_CONTRAST := 1.08
const GRADE_SHADOW_TINT := Color(0.9, 0.95, 1.06)
const GRADE_HIGHLIGHT_TINT := Color(1.06, 1.0, 0.9)

const FOG_SHADER := """
shader_type canvas_item;
render_mode unshaded;
uniform vec4 fog_color : source_color = vec4(0.62, 0.58, 0.54, 1.0);
uniform float density = 0.34;
uniform vec2 drift = vec2(0.012, 0.002);
float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), u.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), u.x), u.y);
}
float fbm(vec2 p) {
	float v = 0.0;
	float a = 0.5;
	for (int i = 0; i < 4; i++) { v += a * noise(p); p *= 2.03; a *= 0.5; }
	return v;
}
void fragment() {
	vec2 p = UV * vec2(5.0, 2.2);
	float n = fbm(p + TIME * drift * 10.0) * 0.65 + fbm(p * 1.7 - TIME * drift * 14.0) * 0.35;
	// Thick near the ground (bottom), thin toward the horizon, absent at the very top.
	float ground = smoothstep(0.15, 0.95, UV.y);
	COLOR = vec4(fog_color.rgb, smoothstep(0.35, 0.85, n) * density * ground);
}
"""

const GRADE_SHADER := """
shader_type canvas_item;
render_mode unshaded;
uniform sampler2D screen_texture : hint_screen_texture, filter_linear_mipmap;
uniform float saturation = 0.9;
uniform float contrast = 1.08;
uniform vec3 shadow_tint = vec3(0.9, 0.95, 1.06);
uniform vec3 highlight_tint = vec3(1.06, 1.0, 0.9);
void fragment() {
	vec3 c = texture(screen_texture, SCREEN_UV).rgb;
	float l = dot(c, vec3(0.299, 0.587, 0.114));
	c = mix(vec3(l), c, saturation);
	c = (c - 0.5) * contrast + 0.5;
	c *= mix(shadow_tint, highlight_tint, smoothstep(0.15, 0.75, l));
	COLOR = vec4(clamp(c, 0.0, 1.0), 1.0);
}
"""

## Menus reuse the layers over the blurred battlefield: no colour grade (it would
## grade the screen behind the menu), more embers.
var with_grade := true
var ember_amount := 14
var fog: ColorRect
var grade: ColorRect
var ash: CPUParticles2D
var embers: CPUParticles2D
var snow_layers: Array[CPUParticles2D] = []
var weather_time := 0.0
var _area := Vector2.ZERO


func _ready() -> void:
	name = "Atmosphere"
	fog = ColorRect.new()
	fog.name = "GroundFog"
	fog.mouse_filter = Control.MOUSE_FILTER_IGNORE
	fog.material = FOREGROUND_FOG_MATERIAL.duplicate() if with_grade else _shader_material(FOG_SHADER)
	fog.z_as_relative = false
	fog.z_index = FOREGROUND_FOG_Z if with_grade else FOG_Z
	add_child(fog)
	if with_grade:
		for index in BLACK_SNOW_COUNTS.size():
			snow_layers.append(_make_black_snow(index))
		ash = snow_layers[0]
	else:
		ash = _make_particles("Ash", 80, 9.0, Color(0.6, 0.57, 0.54, 0.5), false)
		ash.z_index = ASH_Z
	embers = _make_particles("Embers", ember_amount, 5.0, Color(1.0, 0.55, 0.2, 0.9), true)
	embers.z_index = ASH_Z
	if not with_grade:
		# Menu mode: draw in tree order with the backdrop, under the menu itself.
		for child in [fog, ash, embers]:
			child.z_as_relative = true
			child.z_index = 0
		return
	grade = ColorRect.new()
	grade.name = "ColorGrade"
	grade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var grade_material := _shader_material(GRADE_SHADER)
	grade_material.set_shader_parameter("saturation", GRADE_SATURATION)
	grade_material.set_shader_parameter("contrast", GRADE_CONTRAST)
	grade_material.set_shader_parameter("shadow_tint", Vector3(GRADE_SHADOW_TINT.r, GRADE_SHADOW_TINT.g, GRADE_SHADOW_TINT.b))
	grade_material.set_shader_parameter("highlight_tint", Vector3(GRADE_HIGHLIGHT_TINT.r, GRADE_HIGHLIGHT_TINT.g, GRADE_HIGHLIGHT_TINT.b))
	grade.material = grade_material
	grade.z_as_relative = false
	grade.z_index = GRADE_Z
	add_child(grade)


func layout(area: Vector2) -> void:
	if fog == null or area.x <= 0.0 or area.y <= 0.0 or area.is_equal_approx(_area):
		return
	_area = area
	fog.position = Vector2.ZERO if with_grade else Vector2(0.0, area.y * 0.25)
	fog.size = area if with_grade else Vector2(area.x, area.y * 0.75)
	if with_grade:
		(fog.material as ShaderMaterial).set_shader_parameter("aspect", area.x / area.y)
	if grade != null:
		grade.position = Vector2.ZERO
		grade.size = area
	for particles in [ash, embers]:
		particles.emission_rect_extents = Vector2(area.x * 0.6, 8.0)
	# Ash falls from above the top edge; embers rise from the ground.
	ash.position = Vector2(area.x * 0.5, -20.0)
	embers.position = Vector2(area.x * 0.5, area.y * 0.95)
	for index in snow_layers.size():
		var snow := snow_layers[index]
		snow.position = Vector2(area.x * 0.5, -28.0)
		snow.emission_rect_extents = Vector2(area.x * 0.7, 12.0)
		snow.amount = maxi(1, roundi(BLACK_SNOW_COUNTS[index] * clampf(area.x * area.y / (1920.0 * 1080.0), 0.45, 1.5)))
		# Pre-fill the whole height on entry instead of waiting for flakes to fall
		# from the top. Resize work is never repeated by camera/parallax updates.
		snow.lifetime = (area.y + 80.0) / BLACK_SNOW_SPEEDS[index].x + 3.0
		snow.preprocess = snow.lifetime
		snow.emitting = true
		snow.restart()


func _process(delta: float) -> void:
	if not with_grade:
		return
	weather_time += delta
	(fog.material as ShaderMaterial).set_shader_parameter("weather_time", weather_time)
	for index in snow_layers.size():
		# A slow common breeze, with different responses at each depth. Each flake
		# also has its own fall speed, spin and spread from the particle system.
		var breeze := sin(weather_time * 0.27 + index * 1.7) + sin(weather_time * 0.61) * 0.4
		snow_layers[index].gravity = Vector2(breeze * (1.4 + index), 1.6 + index * 0.5)


func _make_black_snow(index: int) -> CPUParticles2D:
	var tint := Color(0.065, 0.058, 0.052, 0.66) if index == 0 else Color(0.028, 0.025, 0.024, 0.9)
	var snow := _make_particles("BlackSnow%d" % index, BLACK_SNOW_COUNTS[index], 24.0, tint, false)
	snow.emitting = false
	# CPUParticles2D's color ramp replaces the base particle colour. Apply the
	# carbon tint at CanvasItem level so the lifetime fade cannot turn flakes white.
	snow.color = Color.WHITE
	snow.self_modulate = tint
	snow.texture = snow_texture()
	snow.z_index = BLACK_SNOW_Z[index]
	snow.fixed_fps = 30
	snow.direction = Vector2(0.13, 1.0)
	snow.spread = 13.0
	snow.initial_velocity_min = BLACK_SNOW_SPEEDS[index].x
	snow.initial_velocity_max = BLACK_SNOW_SPEEDS[index].y
	snow.angular_velocity_min = -95.0 - index * 30.0
	snow.angular_velocity_max = 110.0 + index * 40.0
	snow.angle_min = -180.0
	snow.angle_max = 180.0
	snow.scale_amount_min = BLACK_SNOW_SCALES[index].x
	snow.scale_amount_max = BLACK_SNOW_SCALES[index].y
	return snow


static var black_snow: ImageTexture


## A curled, torn ash flake, rather than a round dot or a bright icy snow crystal.
## Tiny shared texture; purely mathematical, no gameplay/global RNG is consumed.
static func snow_texture() -> ImageTexture:
	if black_snow == null:
		var image := Image.create(32, 32, false, Image.FORMAT_RGBA8)
		for y in 32:
			for x in 32:
				var p := (Vector2(x, y) - Vector2(15.5, 15.5)) / 14.0
				p.x += sin(p.y * 3.0) * 0.2
				var angle := atan2(p.y, p.x)
				var edge := 0.73 + sin(angle * 3.0 + 0.8) * 0.13 + cos(angle * 7.0) * 0.055
				var distance := Vector2(p.x * 1.25, p.y).length()
				var alpha := 1.0 - smoothstep(edge - 0.12, edge + 0.055, distance)
				var fold := 0.68 + 0.32 * smoothstep(-0.25, 0.25, p.x + p.y * 0.35)
				image.set_pixel(x, y, Color(fold, fold, fold, alpha))
		black_snow = ImageTexture.create_from_image(image)
	return black_snow


func _shader_material(code: String) -> ShaderMaterial:
	var shader := Shader.new()
	shader.code = code
	var material := ShaderMaterial.new()
	material.shader = shader
	return material


func _make_particles(particles_name: String, amount: int, lifetime: float, color: Color, rising: bool) -> CPUParticles2D:
	var particles := CPUParticles2D.new()
	particles.name = particles_name
	particles.amount = amount
	particles.lifetime = lifetime
	particles.preprocess = lifetime
	particles.emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
	particles.emission_rect_extents = Vector2(800.0, 8.0)
	particles.direction = Vector2(0.35, -1.0) if rising else Vector2(0.45, 1.0)
	particles.spread = 18.0
	particles.gravity = Vector2(0.0, -6.0) if rising else Vector2(4.0, 10.0)
	particles.initial_velocity_min = 12.0 if rising else 18.0
	particles.initial_velocity_max = 34.0 if rising else 42.0
	particles.angular_velocity_min = -40.0
	particles.angular_velocity_max = 40.0
	particles.scale_amount_min = 1.2 if rising else 0.5
	particles.scale_amount_max = 2.6 if rising else 1.3
	particles.color = color
	var ramp := Gradient.new()
	ramp.set_color(0, Color(1, 1, 1, 0))
	ramp.set_color(1, Color(1, 1, 1, 0))
	ramp.add_point(0.15, Color(1, 1, 1, 1))
	ramp.add_point(0.8, Color(1, 1, 1, 0.8 if not rising else 0.5))
	particles.color_ramp = ramp
	particles.texture = _dot_texture()
	particles.z_as_relative = false
	var unshaded := CanvasItemMaterial.new()
	unshaded.light_mode = CanvasItemMaterial.LIGHT_MODE_UNSHADED
	if rising:
		unshaded.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	particles.material = unshaded
	add_child(particles)
	return particles


static var dot: ImageTexture


static func _dot_texture() -> ImageTexture:
	if dot == null:
		var image := Image.create(8, 8, false, Image.FORMAT_RGBA8)
		for y in 8:
			for x in 8:
				var d := Vector2(x - 3.5, y - 3.5).length() / 4.0
				image.set_pixel(x, y, Color(1, 1, 1, clampf(1.0 - d, 0.0, 1.0)))
		dot = ImageTexture.create_from_image(image)
	return dot
