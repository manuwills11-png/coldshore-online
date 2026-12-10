extends SceneTree
func _init():
	for c in ["Terrain3DAssets"]:
		if not ClassDB.class_exists(c): print(c, " missing"); continue
		var props := []
		for p in ClassDB.class_get_property_list(c, true): props.append("%s:%d" % [p.name, p.type])
		print("PROPS ", c, " ", props)
		var ms := []
		for m in ClassDB.class_get_method_list(c, true): ms.append(m.name)
		print("METH ", c, " ", ms)
	quit()
