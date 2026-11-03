class_name GameSfx
extends RefCounted

## Static entry point to the Sfx autoload. Scripts call GameSfx.play(&"name") instead of
## the autoload name, because command-line runs (-s tests, Balance Lab, tools) compile
## scripts before autoload names exist. No-op without the autoload.


static func play(sound: StringName, volume_offset := 0.0) -> bool:
	var tree := Engine.get_main_loop() as SceneTree
	var sfx := tree.root.get_node_or_null("Sfx") if tree != null else null
	if sfx == null:
		return false
	return sfx.play(sound, volume_offset)
