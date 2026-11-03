extends Node

## Sound effects (presentation only). Sounds live in res://audio/sfx/<name>.ogg (or .wav); a
## name with variants is stored as <name>_1.ogg, <name>_2.ogg, ... and one is picked at
## random. Built from free CC0 / CC-BY packs by tools/audio/build_sfx.py (sources and
## licences: audio/sfx/CREDITS.md).
## Each sound has a volume, a voice limit and a minimum interval (real time), so a
## crowded battle at 4x speed cannot turn into noise. Silent without a display (tests).
## Call GameSfx.play(&"name") (see game_sfx.gd). Buttons click by themselves (autoload UiPolish); drags
## pick up and drop through the drag notifications below.

const DIRECTORY := "res://audio/sfx/"
const POOL_SIZE := 28
const DEFAULT := {"db": -6.0, "voices": 2, "interval": 0.05, "pitch": 0.04}
## Per-sound settings, overriding DEFAULT.
const SOUNDS := {
	&"ui_hover": {"db": -22.0, "voices": 1, "interval": 0.06, "pitch": 0.06},
	&"ui_click": {"db": -10.0, "voices": 2, "interval": 0.04},
	&"ui_confirm": {"db": -8.0, "voices": 1},
	&"ui_tab": {"db": -12.0, "voices": 1},
	&"ui_error": {"db": -16.0, "voices": 1, "interval": 0.3, "pitch": 0.0},
	&"drag_pick": {"db": -10.0, "voices": 1},
	&"drag_drop": {"db": -8.0, "voices": 1},
	&"drag_cancel": {"db": -14.0, "voices": 1},
	&"item_equip": {"db": -7.0, "voices": 1},
	&"coin_buy": {"db": -8.0, "voices": 1, "interval": 0.15},
	&"coin_sell": {"db": -8.0, "voices": 1, "interval": 0.15},
	&"ability_pick": {"db": -6.0, "voices": 1},
	&"card_select": {"db": -7.0, "voices": 1},
	&"card_unselect": {"db": -10.0, "voices": 1},
	&"march": {"db": -5.0, "voices": 1},
	&"level_up": {"db": -8.0, "voices": 1, "interval": 0.25},
	&"assign_job": {"db": -8.0, "voices": 1},
	&"hit_blade": {"db": -12.0, "voices": 4, "interval": 0.035, "pitch": 0.1},
	&"hit_spear": {"db": -12.0, "voices": 3, "interval": 0.04, "pitch": 0.1},
	&"hit_heavy": {"db": -9.0, "voices": 3, "interval": 0.06, "pitch": 0.06},
	&"hit_club": {"db": 1.0, "voices": 3, "interval": 0.06, "pitch": 0.05},
	&"ogre_roar": {"db": -7.0, "voices": 2, "interval": 0.35, "pitch": 0.07},
	&"hit_militia": {"db": -11.0, "voices": 4, "interval": 0.035, "pitch": 0.08},
	&"hit_arrow": {"db": -14.0, "voices": 3, "interval": 0.04, "pitch": 0.1},
	&"hit_magic": {"db": -13.0, "voices": 3, "interval": 0.05, "pitch": 0.08},
	&"hit_fire": {"db": -12.0, "voices": 2, "interval": 0.08},
	&"bow_shot": {"db": -17.0, "voices": 3, "interval": 0.04, "pitch": 0.08},
	&"fire_shot": {"db": -14.0, "voices": 2, "interval": 0.06},
	&"dart_shot": {"db": -16.0, "voices": 2, "interval": 0.04},
	&"magic_shot": {"db": -15.0, "voices": 2, "interval": 0.06},
	&"cast_magic": {"db": -12.0, "voices": 2, "interval": 0.15},
	&"cast_fire": {"db": -11.0, "voices": 2, "interval": 0.15},
	&"cast_curse": {"db": -11.0, "voices": 2, "interval": 0.15},
	&"heal": {"db": -15.0, "voices": 2, "interval": 0.2},
	&"crit": {"db": -10.0, "voices": 2, "interval": 0.08},
	&"death": {"db": -9.0, "voices": 2, "interval": 0.12, "pitch": 0.1},
	&"death_major": {"db": -5.0, "voices": 1, "interval": 0.3},
	&"death_monster": {"db": -9.0, "voices": 2, "interval": 0.12, "pitch": 0.1},
	&"summon": {"db": -10.0, "voices": 2, "interval": 0.2},
	&"rank_up": {"db": -9.0, "voices": 1, "interval": 0.3},
	&"stun": {"db": -14.0, "voices": 2, "interval": 0.15},
	&"shield": {"db": -15.0, "voices": 2, "interval": 0.2},
	&"battle_start": {"db": 0.0, "voices": 1, "pitch": 0.0},
	&"victory": {"db": -6.0, "voices": 1, "pitch": 0.0},
	&"defeat": {"db": -6.0, "voices": 1, "pitch": 0.0},
	&"betrayal": {"db": -6.0, "voices": 1, "pitch": 0.0},
}

var enabled := true
## Master volume offset for every effect, in dB.
var volume_db := 0.0
var players: Array[AudioStreamPlayer] = []
## name -> Array[AudioStream] (empty when the sound has no file).
var streams := {}
var last_played := {}


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	enabled = DisplayServer.get_name() != "headless"
	if not enabled:
		return
	for index in POOL_SIZE:
		var player := AudioStreamPlayer.new()
		player.name = "Voice%d" % index
		player.bus = &"SFX"
		add_child(player)
		players.append(player)


## Plays a sound. volume_offset adds dB; returns false when it was skipped.
func play(sound: StringName, volume_offset := 0.0) -> bool:
	if not enabled:
		return false
	var bus_index := AudioServer.get_bus_index(&"SFX")
	if bus_index >= 0 and (AudioServer.is_bus_mute(bus_index) or AudioServer.get_bus_volume_linear(bus_index) <= 0.0):
		return false
	var variants := _streams_for(sound)
	if variants.is_empty():
		return false
	var settings: Dictionary = DEFAULT.merged(SOUNDS.get(sound, {}), true)
	var now := Time.get_ticks_msec() / 1000.0
	if now - float(last_played.get(sound, -100.0)) < float(settings.interval):
		return false
	var playing := 0
	var free_player: AudioStreamPlayer
	var oldest: AudioStreamPlayer
	for player in players:
		if player.playing:
			if player.get_meta("sound", &"") == sound:
				playing += 1
			if oldest == null or float(player.get_meta("started", 0.0)) < float(oldest.get_meta("started", 0.0)):
				oldest = player
		elif free_player == null:
			free_player = player
	if playing >= int(settings.voices):
		return false
	var player := free_player if free_player != null else oldest
	if player == null:
		return false
	last_played[sound] = now
	player.stop()
	player.bus = &"UI" if String(sound).begins_with("ui_") else &"SFX"
	player.stream = variants[randi() % variants.size()]
	player.volume_db = float(settings.db) + volume_db + volume_offset
	var jitter := float(settings.pitch)
	player.pitch_scale = 1.0 + randf_range(-jitter, jitter)
	player.set_meta("sound", sound)
	player.set_meta("started", now)
	player.play()
	return true


func has_sound(sound: StringName) -> bool:
	return not _streams_for(sound).is_empty()


func _streams_for(sound: StringName) -> Array:
	if streams.has(sound):
		return streams[sound]
	var found: Array = []
	var single := _existing(DIRECTORY + String(sound))
	if not single.is_empty():
		_append_stream(found, single)
	else:
		var index := 1
		var variant := _existing("%s%s_%d" % [DIRECTORY, sound, index])
		while not variant.is_empty():
			_append_stream(found, variant)
			index += 1
			variant = _existing("%s%s_%d" % [DIRECTORY, sound, index])
	streams[sound] = found
	return found


## Returns the path of base + ".ogg" or base + ".wav" (Ogg preferred), or "".
func _existing(base: String) -> String:
	for extension in [".ogg", ".wav"]:
		if FileAccess.file_exists(base + extension) or ResourceLoader.exists(base + extension):
			return base + extension
	return ""


## Reads the raw file when it is on disk (editor runs never depend on a stale or
## missing .godot/imported cache); exported builds fall back to the imported resource.
func _append_stream(found: Array, path: String) -> void:
	var stream: AudioStream = null
	if FileAccess.file_exists(path):
		if path.ends_with(".ogg"):
			stream = AudioStreamOggVorbis.load_from_file(path)
		else:
			stream = AudioStreamWAV.load_from_file(path)
	if stream == null and ResourceLoader.exists(path):
		stream = load(path) as AudioStream
	if stream != null:
		found.append(stream)


func _notification(what: int) -> void:
	if not enabled or not is_inside_tree():
		return
	if what == NOTIFICATION_DRAG_BEGIN:
		play(&"drag_pick")
	elif what == NOTIFICATION_DRAG_END:
		play(&"drag_drop" if get_viewport().gui_is_drag_successful() else &"drag_cancel")
