extends Node3D
# Renders the clinic's upstairs room from the player's spot in four directions (for staging cutscenes).
func _ready():
	var wb = load("res://scripts/world_builder.gd").new(); wb.name = "World"; add_child(wb)
	wb.heights = FileAccess.get_file_as_bytes("res://terrain/height.bin").to_float32_array()
	wb.layout = JSON.parse_string(FileAccess.get_file_as_string("res://terrain/layout.json"))
	wb.static_root = Node3D.new(); wb.add_child(wb.static_root)
	wb._build_items()
	var env := WorldEnvironment.new(); env.environment = Environment.new(); env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR; env.environment.ambient_light_color = Color(0.7, 0.7, 0.7); env.environment.ambient_light_energy = 1.0; add_child(env)
	var cam := Camera3D.new(); add_child(cam); cam.fov = 80; cam.current = true
	var spots := [[Vector3(31.5, 12.9, -30.8), "A"], [Vector3(29.5, 12.9, -32.0), "B"]]
	for sp in spots:
		for k in 4:
			cam.global_position = sp[0]; cam.rotation = Vector3(-0.15, k * PI / 2, 0)
			await get_tree().process_frame; await get_tree().process_frame; await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_jpg("user://look_%s%d.jpg" % [sp[1], k])
	get_tree().quit()
