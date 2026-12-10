extends SceneTree
func _init():
	for src in ["kit3:FH_h1", "wpn_real:R_m9", "props:HP_drums"]:
		var p = src.split(":")
		var inst = (load("res://assets/models/%s.glb" % p[0]) as PackedScene).instantiate()
		var n = inst.find_child(p[1], true, false)
		for mi in n.find_children("*", "MeshInstance3D", true, false) + ([n] if n is MeshInstance3D else []):
			for s in mi.mesh.get_surface_count():
				var m = mi.mesh.surface_get_material(s)
				print(src, " ", mi.name, " surf", s, " ", m, " ", (m.albedo_texture if m is BaseMaterial3D else null), " ", (m.albedo_color if m is BaseMaterial3D else null))
	quit()
