extends SceneTree
# Renders each gun from the side and from the player's view, to check orientation and hold offsets.
func _init():
	var root := Node3D.new(); get_root().add_child(root)
	var wb = load("res://scripts/world_builder.gd").new()
	var l := DirectionalLight3D.new(); l.rotation_degrees = Vector3(-40, 30, 0); root.add_child(l)
	var env := WorldEnvironment.new(); env.environment = Environment.new(); env.environment.background_mode = Environment.BG_COLOR; env.environment.background_color = Color(0.5, 0.55, 0.6); env.environment.ambient_light_color = Color(0.6, 0.6, 0.6); env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR; root.add_child(env)
	var cam := Camera3D.new(); root.add_child(cam); cam.current = true
	var x := 0.0
	for src in ["wpn_real:R_m9", "wpn_real:R_akm", "wpn_real:R_r870"]:
		var m: Node3D = wb.clone_of(src)
		var holder := Node3D.new(); holder.add_child(m); m.rotation.y = PI / 2
		holder.position = Vector3(0, x, 0); root.add_child(holder); x += 0.4
		var mk := MeshInstance3D.new(); var sm := SphereMesh.new(); sm.radius = 0.02; sm.height = 0.04; mk.mesh = sm
		var mm := StandardMaterial3D.new(); mm.albedo_color = Color(1, 0, 0); mm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED; mk.material_override = mm
		mk.position = Vector3(0, x - 0.4, -0.55); root.add_child(mk)
	cam.position = Vector3(2.0, 0.4, 0); cam.look_at(Vector3(0, 0.4, 0)); cam.fov = 35
	await process_frame; await process_frame; await RenderingServer.frame_post_draw
	get_root().get_texture().get_image().save_jpg("user://guns_side.jpg")
	quit()
