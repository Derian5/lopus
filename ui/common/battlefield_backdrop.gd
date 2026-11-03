class_name BattlefieldBackdrop
extends Control

## Menu background (main menu, encounter choice, run outcome): the battlefield video,
## blurred and darkened, with drifting fog, ash and rising embers over it. Without a
## display (headless tests) or without the video it shows the still battleground.

const VIDEO_PATH := "res://graphics/battleground/battleground_back.ogv"
const STILL := preload("res://graphics/battleground.png")
const ATMOSPHERE := preload("res://combat/vfx/battlefield_atmosphere.gd")

const BLUR_SHADER := """
shader_type canvas_item;
uniform float radius = 0.006;
uniform float darken = 0.42;
uniform vec3 tint = vec3(1.0, 0.86, 0.72);
void fragment() {
	vec2 aspect = vec2(1.0, 1.78);
	vec3 sum = texture(TEXTURE, UV).rgb;
	float weight = 1.0;
	// Golden-angle spiral: a soft disc blur in one pass.
	for (int i = 1; i < 28; i++) {
		float r = sqrt(float(i) / 27.0) * radius;
		float a = float(i) * 2.39996;
		float w = 1.0 - float(i) / 32.0;
		sum += texture(TEXTURE, UV + vec2(cos(a), sin(a)) * r * aspect).rgb * w;
		weight += w;
	}
	vec3 c = sum / weight;
	float l = dot(c, vec3(0.299, 0.587, 0.114));
	c = mix(vec3(l), c, 0.7) * tint;
	COLOR = vec4(c * darken, 1.0);
}
"""

## How dark the battlefield is (multiplier on its colour).
@export_range(0.1, 1.0, 0.01) var darken := 0.42
@export_range(0.0, 0.02, 0.001) var blur := 0.006

var picture: Control
var atmosphere: Node2D
static var shader: Shader


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip_contents = true
	if shader == null:
		shader = Shader.new()
		shader.code = BLUR_SHADER
	var material := ShaderMaterial.new()
	material.shader = shader
	material.set_shader_parameter("darken", darken)
	material.set_shader_parameter("radius", blur)
	var video := load(VIDEO_PATH) as VideoStream if DisplayServer.get_name() != "headless" and ResourceLoader.exists(VIDEO_PATH) else null
	if video != null:
		var player := VideoStreamPlayer.new()
		player.stream = video
		player.expand = true
		player.volume_db = -80.0
		if "loop" in player:
			player.set("loop", true)
		player.finished.connect(player.play)
		picture = player
	else:
		var still := TextureRect.new()
		still.texture = STILL
		still.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		still.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		picture = still
	picture.name = "Battlefield"
	picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
	picture.material = material
	add_child(picture)
	if picture is VideoStreamPlayer:
		(picture as VideoStreamPlayer).play()
	atmosphere = ATMOSPHERE.new()
	atmosphere.with_grade = false
	atmosphere.ember_amount = 34
	add_child(atmosphere)
	resized.connect(_layout)
	_layout()


func _layout() -> void:
	if picture == null:
		return
	# Cover the screen, a little overscan so the blur never shows an edge.
	var content := Vector2(1888.0, 1072.0)
	var scale := maxf(size.x / content.x, size.y / content.y) * 1.04
	picture.size = content * scale
	picture.position = (size - picture.size) * 0.5
	atmosphere.layout(size)
	queue_redraw()


func _draw() -> void:
	pass
