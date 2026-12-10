extends SceneTree
func _init():
	var wb = load("res://scripts/world_builder.gd").new(); get_root().add_child(wb); await process_frame
	wb.heights = FileAccess.get_file_as_bytes("res://terrain/height.bin").to_float32_array()
	wb._build_terrain()
	var cam := Camera3D.new(); get_root().add_child(cam); cam.position = Vector3(-60, 12, 6); cam.rotation.y = -PI/2; cam.current = true
	wb.terrain.set_camera(cam)
	for i in 5: await process_frame
	await RenderingServer.frame_post_draw
	get_root().get_texture().get_image().save_jpg("user://t3d.jpg")
	quit()
