extends SceneTree
## Small local contact sheet for matching existing item artwork; no screenshot.

func _initialize() -> void:
	var names := ["butcher_cleaver", "spiked_cuirassier", "necromagister_skull", "lamp_of_penance", "traitor_stiletto", "thorn_crown"]
	var image := Image.create(384,256,false,Image.FORMAT_RGB8)
	image.fill(Color(0.025,0.02,0.02))
	for index in names.size():
		var tile := Image.load_from_file("res://graphics/ui/item_icons/warcraft/"+names[index]+".png")
		tile.resize(128,128,Image.INTERPOLATE_LANCZOS)
		tile.convert(Image.FORMAT_RGB8)
		image.blit_rect(tile,Rect2i(0,0,128,128),Vector2i((index%3)*128,(index/3)*128))
	var args := OS.get_cmdline_user_args()
	var output := args[0] if not args.is_empty() else "user://job_item_style_reference.jpg"
	var error := image.save_jpg(output,0.85)
	print("Style reference: ",output," · ",error_string(error))
	quit(0 if error==OK else 1)
