extends Node3D
# Renders every GLB in res://assets/models/harbor/ (or CS_LOOK=comma list) in a lit turntable pose, one jpg each.
func _ready():
	var env := WorldEnvironment.new(); env.environment = Environment.new()
	var sky := Sky.new(); var pm := ProceduralSkyMaterial.new(); pm.sky_top_color = Color(0.35, 0.45, 0.62); pm.sky_horizon_color = Color(0.75, 0.72, 0.68); pm.ground_bottom_color = Color(0.3, 0.28, 0.25); sky.sky_material = pm
	env.environment.background_mode = Environment.BG_SKY; env.environment.sky = sky; env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.environment.tonemap_mode = Environment.TONE_MAPPER_AGX; env.environment.ambient_light_energy = 0.45; env.environment.tonemap_exposure = 0.85; env.environment.ssao_enabled = true; add_child(env)
	var sun := DirectionalLight3D.new(); sun.rotation_degrees = Vector3(-38, 35, 0); sun.light_energy = 0.9; sun.shadow_enabled = true; add_child(sun)
	var ground := MeshInstance3D.new(); var pl := PlaneMesh.new(); pl.size = Vector2(400, 400); ground.mesh = pl
	var gm := StandardMaterial3D.new(); gm.albedo_color = Color(0.42, 0.42, 0.4); ground.material_override = gm; add_child(ground)
	var cam := Camera3D.new(); cam.fov = 45; cam.far = 2000; add_child(cam); cam.current = true
	var files: Array = []
	if OS.get_environment("CS_LOOK") != "": files = Array(OS.get_environment("CS_LOOK").split(","))
	else:
		for f in DirAccess.get_files_at("res://assets/models/harbor"):
			if f.ends_with(".glb"): files.append(f.get_basename())
	for f in files:
		var ps := load("res://assets/models/harbor/%s.glb" % f) as PackedScene
		if ps == null: print("missing ", f); continue
		var n := ps.instantiate(); add_child(n)
		var box := AABB(); var first := true
		for mi in n.find_children("*", "MeshInstance3D", true, false):
			var b: AABB = (mi as MeshInstance3D).global_transform * (mi as MeshInstance3D).get_aabb()
			box = b if first else box.merge(b); first = false
		(n as Node3D).position.y = -box.position.y; box.position.y = 0.0
		var c := box.get_center(); var r := maxf(box.size.length() * 0.62, 3.0)
		for k in 2:
			var dir := Vector3(0.75, 0.42, 0.95).normalized() if k == 0 else Vector3(-0.6, 0.3, -1.0).normalized()
			cam.global_position = c + dir * r * 1.6; cam.look_at(c, Vector3.UP)
			cam.global_position.y = maxf(cam.global_position.y, 1.0)
			for i in 3: await get_tree().process_frame
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_jpg("user://look_%s_%d.jpg" % [f, k], 0.88)
		print("look ", f, " size ", box.size)
		n.queue_free(); await get_tree().process_frame
	get_tree().quit()
