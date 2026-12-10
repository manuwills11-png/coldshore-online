extends Node3D
# Maps the Hartwell house (the clinic): for each 0.5 m cell, the heights of walkable floors found by rays from above.
func _ready():
	var wb = load("res://scripts/world_builder.gd").new(); wb.name = "World"; add_child(wb)
	wb.heights = FileAccess.get_file_as_bytes("res://terrain/height.bin").to_float32_array()
	wb.layout = JSON.parse_string(FileAccess.get_file_as_string("res://terrain/layout.json"))
	wb.static_root = Node3D.new(); wb.add_child(wb.static_root)
	wb._build_items()
	for i in 3: await get_tree().physics_frame
	var space := get_world_3d().direct_space_state
	var bodies: Array = wb.static_root.find_children("*", "StaticBody3D", true, false)
	print("ROW bodies ", bodies.size())
	for b in bodies:
		if b.get_parent().name.begins_with("VIC") or str(b.get_parent().name).contains("VIC"):
			print("ROW vic body at ", b.global_position, " shapes ", b.get_child_count(), " first ", b.get_child(0).global_transform.origin if b.get_child_count() else null)
	var vic: Node3D = wb.static_root.get_child(0)
	print("ROW first item ", vic.name, " ", vic.global_position, " aabb ", wb.aabb_of(vic))
	# open space on each floor: distance to the nearest wall in 8 directions, at chest height
	for fl in [[9.15, 8.6], [11.75, 11.22]]:
		var best := []
		var z := -45.0
		while z < -26.0:
			var x := 24.0
			while x < 45.0:
				var down := space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(x, fl[0], z), Vector3(x, fl[0] - 2.5, z)))
				if not down.is_empty() and absf(down.position.y - fl[1]) < 0.45:
					var mn := 99.0; var sm := 0.0
					for k in 8:
						var a := k * TAU / 8.0; var d := Vector3(cos(a), 0, sin(a))
						var h := space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(x, fl[0], z), Vector3(x, fl[0], z) + d * 8.0))
						var dist: float = 8.0 if h.is_empty() else Vector3(x, fl[0], z).distance_to(h.position)
						mn = minf(mn, dist); sm += dist
					best.append([mn, sm, x, z])
				x += 0.5
			z += 0.5
		best.sort_custom(func(a, b): return a[0] > b[0])
		print("ROOM floor ", fl[1], " top: ", best.slice(0, 12))
	get_tree().quit()
	return
	var rows := []
	var z := -62.0
	while z < -24.0:
		var row := ""
		var x := 9.0
		while x < 47.0:
			var hs := []
			var top := 30.0
			for k in 12:
				var q := PhysicsRayQueryParameters3D.create(Vector3(x, top, z), Vector3(x, 0, z))
				var h := space.intersect_ray(q)
				if h.is_empty(): break
				if h.normal.y > 0.7: hs.append(h.position.y)
				top = h.position.y - 0.3
			# classify: ground floor ~8-8.6, upper ~11-12, roof higher
			var c := "."
			var has_g := hs.any(func(v): return v < 9.4 and v > 7.5)
			var has_u := hs.any(func(v): return v > 10.3 and v < 13.5)
			for v in hs:
				if v > 8.3 and v < 11.0: print("ST ", x, " ", z, " ", snappedf(v, 0.01))
			if has_g and has_u: c = "B"
			elif has_u: c = "U"
			elif has_g: c = "g"
			row += c
			x += 0.5
		rows.append("%6.1f %s" % [z, row])
		z += 0.5
	for r in rows: print("ROW ", r)
	get_tree().quit()
