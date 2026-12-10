extends Node3D
## Builds the phase-1 county from terrain/*.bin + terrain/layout.json (written by tools/gen_world.py):
## Terrain3D landscape, road meshes, houses, props, Jolt rigid bodies, forest multimeshes, grass, sea, and the Recast navmesh.

signal built

const N := 1024
const HALF := 512
const TEX := ["sparse_grass", "forrest_ground_01", "rocky_terrain_02", "brown_mud_leaves_01", "asphalt_02", "coast_sand_rocks_02"]
const NAV_RADIUS := 330.0

var heights := PackedFloat32Array()
var mask := PackedByteArray()
var obstacles: Array = []    # [Transform3D, AABB] boxes fed to the navmesh bake
var _lib_cache := {}
var layout := {}
var terrain: Node3D
var nav_region: NavigationRegion3D
var static_root: Node3D
var libs := {}            # "kit3" -> instanced scene (kept out of the tree) used as a parts library
var explosive_scene_script := preload("res://scripts/explosive.gd")
var lights_budget := 14

func build() -> void:
	heights = FileAccess.get_file_as_bytes("res://terrain/height.bin").to_float32_array()
	mask = FileAccess.get_file_as_bytes("res://terrain/mask.bin")
	layout = JSON.parse_string(FileAccess.get_file_as_string("res://terrain/layout.json"))
	static_root = Node3D.new(); static_root.name = "Static"; add_child(static_root)
	for step in (OS.get_environment("CS_STEPS").split(",") if OS.get_environment("CS_STEPS") != "" else ["_build_terrain", "_build_sea", "_build_roads", "_build_items", "_build_harbor", "_build_forest", "_build_grass"]):
		var t0 := Time.get_ticks_msec()
		call(step)
		print("BUILD ", step, " ", Time.get_ticks_msec() - t0, " ms")
	await _bake_navmesh()
	built.emit()

## ---------- heights
func height_at(x: float, z: float) -> float:
	var fx := clampf(x + HALF, 0, N - 1.001); var fz := clampf(z + HALF, 0, N - 1.001)
	var ix := int(fx); var iz := int(fz); var tx := fx - ix; var tz := fz - iz
	var a := heights[iz * N + ix]; var b := heights[iz * N + ix + 1]
	var c := heights[(iz + 1) * N + ix]; var d := heights[(iz + 1) * N + ix + 1]
	return lerpf(lerpf(a, b, tx), lerpf(c, d, tx), tz)

## ---------- Terrain3D (repo 2), with a plain mesh fallback where the extension isn't available
func _build_terrain() -> void:
	var himg := Image.create_from_data(N, N, false, Image.FORMAT_RF, heights.to_byte_array())
	if ClassDB.class_exists("Terrain3D") and OS.get_environment("CS_MESHTERRAIN") == "":
		var cbytes := FileAccess.get_file_as_bytes("res://terrain/control.bin")
		var cimg := Image.create_from_data(N, N, false, Image.FORMAT_RF, cbytes)
		var t: Node3D = ClassDB.instantiate("Terrain3D")
		t.name = "Terrain3D"
		if OS.get_environment("CS_T3DDEBUG") != "": t.set("debug_level", 2)
		DirAccess.make_dir_recursive_absolute("user://terrain3d")
		t.set("data_directory", "user://terrain3d")
		t.set("region_size", 1024)
		t.set("vertex_spacing", 1.0)
		var mat: Resource = ClassDB.instantiate("Terrain3DMaterial")
		mat.set("auto_shader", true)
		mat.set("world_background", 0)          # NONE: nothing outside the regions
		mat.set_shader_param("auto_slope", 4.5)
		mat.set_shader_param("auto_base_texture", 0)
		mat.set_shader_param("auto_overlay_texture", 2)
		mat.set_shader_param("blend_sharpness", 0.82)
		t.set("material", mat)
		var assets: Resource = ClassDB.instantiate("Terrain3DAssets")
		var scales := [0.11, 0.14, 0.07, 0.12, 0.09, 0.1]
		for i in TEX.size():
			var ta: Resource = ClassDB.instantiate("Terrain3DTextureAsset")
			ta.set("name", TEX[i])
			ta.set("albedo_texture", load("res://assets/tex/%s_alb_h.png" % TEX[i]))
			ta.set("normal_texture", load("res://assets/tex/%s_nrm_r.png" % TEX[i]))
			ta.set("uv_scale", scales[i])
			ta.set("detiling_rotation", 0.25)
			assets.call("set_texture", i, ta)
		t.set("collision_mode", 3)          # FULL_GAME: the whole terrain has collision (zombies far away need ground too)
		add_child(t)
		t.set("assets", assets)             # after entering the tree, so the texture arrays get generated
		assets.call("update_texture_list")
		var data: Object = t.get("data")
		data.call("import_images", [himg, cimg, null], Vector3(-HALF, 0, -HALF), 0.0, 1.0)
		t.set("mesh_lods", 7)
		t.set("cast_shadows", 1)
		terrain = t
	else:
		terrain = _mesh_terrain()
		add_child(terrain)

func _mesh_terrain() -> Node3D:
	# 2 m grid fallback with the same heights (used by the web build if Terrain3D can't load there).
	var root := Node3D.new(); root.name = "TerrainMesh"
	var step := 2; var n := N / step
	var st := SurfaceTool.new(); st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for iz in n:
		for ix in n:
			var x := ix * step - HALF; var z := iz * step - HALF
			st.set_uv(Vector2(x, z) * 0.12); st.add_vertex(Vector3(x, height_at(x, z), z))
	for iz in n - 1:
		for ix in n - 1:
			var i := iz * n + ix
			st.add_index(i); st.add_index(i + 1); st.add_index(i + n)
			st.add_index(i + 1); st.add_index(i + n + 1); st.add_index(i + n)
	st.generate_normals()
	var mi := MeshInstance3D.new(); mi.mesh = st.commit()
	var m := StandardMaterial3D.new()
	m.albedo_texture = load("res://assets/tex/sparse_grass_alb_h.png"); m.normal_enabled = true
	m.normal_texture = load("res://assets/tex/sparse_grass_nrm_r.png"); m.roughness = 0.95
	mi.material_override = m; root.add_child(mi)
	var body := StaticBody3D.new(); var cs := CollisionShape3D.new(); var hs := HeightMapShape3D.new()
	hs.map_width = N; hs.map_depth = N; hs.map_data = heights; cs.shape = hs
	body.position = Vector3(-0.5, 0, -0.5); body.add_child(cs); root.add_child(body)
	return root

## ---------- sea
var harbor: Node3D
func _build_harbor() -> void:
	if not layout.has("harbor"): return
	harbor = Node3D.new(); harbor.set_script(load("res://scripts/harbor.gd")); add_child(harbor)
	harbor.build(self, layout.harbor)

func _build_sea() -> void:
	var mi := MeshInstance3D.new(); mi.name = "Sea"
	var pm := PlaneMesh.new(); pm.size = Vector2(3000, 3000); pm.subdivide_width = 200; pm.subdivide_depth = 200
	mi.mesh = pm; mi.position = Vector3(900, -0.2, 0)
	var m := ShaderMaterial.new(); m.shader = load("res://shaders/water.gdshader"); mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)

## ---------- roads: asphalt ribbons laid on the smoothed road heights, with painted centre lines
func _build_roads() -> void:
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = load("res://assets/tex/road_diff.jpg"); mat.normal_enabled = true
	mat.normal_texture = load("res://assets/tex/road_nor_gl.jpg"); mat.roughness_texture = load("res://assets/tex/road_rough.jpg")
	mat.uv1_scale = Vector3(1, 1, 1); mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	var line_mat := StandardMaterial3D.new(); line_mat.albedo_color = Color(0.82, 0.75, 0.45); line_mat.roughness = 0.7
	for r in layout.roads:
		var pts: Array = r.pts; var w: float = r.w
		var st := SurfaceTool.new(); st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var lst := SurfaceTool.new(); lst.begin(Mesh.PRIMITIVE_TRIANGLES)
		var dist := 0.0
		var prev := Vector3.ZERO
		for i in pts.size():
			var p := Vector3(pts[i][0], pts[i][1] + 0.04, pts[i][2])
			var a := Vector3(pts[max(i - 1, 0)][0], 0, pts[max(i - 1, 0)][2]); var b := Vector3(pts[min(i + 1, pts.size() - 1)][0], 0, pts[min(i + 1, pts.size() - 1)][2])
			var dir := (b - a).normalized(); var nrm := Vector3(-dir.z, 0, dir.x)
			if i > 0: dist += p.distance_to(prev)
			prev = p
			for s in [-1.0, 1.0]:
				var q: Vector3 = p + nrm * s * w * 0.5
				st.set_uv(Vector2((s * 0.5 + 0.5) * w / 6.0, dist / 6.0)); st.set_normal(Vector3.UP); st.add_vertex(q)
			for s in [-1.0, 1.0]:
				lst.set_normal(Vector3.UP); lst.set_uv(Vector2(0, dist)); lst.add_vertex(p + nrm * s * 0.07 + Vector3.UP * 0.01)
		for i in pts.size() - 1:
			var k := i * 2
			for idx in [k, k + 2, k + 1, k + 1, k + 2, k + 3]: st.add_index(idx)
			if i % 3 != 2:         # dashed centre line
				for idx in [k, k + 2, k + 1, k + 1, k + 2, k + 3]: lst.add_index(idx)
		st.generate_tangents()
		var mi := MeshInstance3D.new(); mi.mesh = st.commit(); mi.material_override = mat; mi.name = "Road_" + str(r.name)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)
		var li := MeshInstance3D.new(); li.mesh = lst.commit(); li.material_override = line_mat; li.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(li)

## ---------- the model library
func mask_at(x: float, z: float) -> int:
	return mask[clampi(int(z + HALF), 0, N - 1) * N + clampi(int(x + HALF), 0, N - 1)]

func lib_node(src: String) -> Node3D:
	if _lib_cache.has(src): return _lib_cache[src]
	var parts := src.split(":")
	if not libs.has(parts[0]):
		var ps: PackedScene = load("res://assets/models/%s.glb" % parts[0])
		libs[parts[0]] = ps.instantiate()
	var n: Node = libs[parts[0]].find_child(parts[1], true, false)
	_lib_cache[src] = n
	return n as Node3D

func clone_of(src: String) -> Node3D:
	var n := lib_node(src)
	if n == null:
		push_warning("missing part " + src); return null
	var c: Node3D = n.duplicate()
	c.transform = Transform3D.IDENTITY
	return c

static func aabb_of(n: Node) -> AABB:
	var box := AABB(); var first := true
	var stack := [[n, Transform3D.IDENTITY]]
	while stack.size():
		var e: Array = stack.pop_back(); var node: Node = e[0]; var xf: Transform3D = e[1]
		if node is Node3D and node != n: xf = xf * (node as Node3D).transform
		if node is MeshInstance3D and (node as MeshInstance3D).mesh:
			var b := xf * (node as MeshInstance3D).mesh.get_aabb()
			box = b if first else box.merge(b); first = false
		for ch in node.get_children(): stack.push_back([ch, xf])
	return box

func _shadowify(n: Node, cast: bool) -> void:
	for m in n.find_children("*", "MeshInstance3D", true, false):
		(m as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if cast else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		(m as MeshInstance3D).visibility_range_end = 420.0
		(m as MeshInstance3D).visibility_range_end_margin = 30.0
		(m as MeshInstance3D).visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF

## ---------- houses, props, cars, physics props
func _build_items() -> void:
	var rng := RandomNumberGenerator.new(); rng.seed = 77
	for it in layout.items:
		var node := clone_of(it.src)
		if node == null: continue
		var p := Vector3(it.p[0], it.p[1], it.p[2]); var rot: float = it.r
		var sc: float = it.get("scale", 1.0)
		node.scale = Vector3.ONE * sc
		var box := aabb_of(node)
		box = AABB(box.position * sc, box.size * sc)
		_shadowify(node, true)
		match it.c:
			"rigid":
				var rb := RigidBody3D.new()
				rb.mass = it.get("mass", 20.0); rb.position = p + Vector3.UP * 0.05; rb.rotation.y = rot
				rb.continuous_cd = true; rb.can_sleep = true; rb.sleeping = true
				rb.add_to_group("props"); rb.set_meta("iid", layout.items.find(it))
				var cs := CollisionShape3D.new()
				if str(it.src).ends_with("barrel"):
					var cyl := CylinderShape3D.new(); cyl.radius = max(box.size.x, box.size.z) * 0.5; cyl.height = box.size.y; cs.shape = cyl
				else:
					var bs := BoxShape3D.new(); bs.size = box.size; cs.shape = bs
				cs.position = box.get_center()
				rb.add_child(cs); rb.add_child(node)
				if it.get("explosive", false):
					rb.set_script(explosive_scene_script)
					_tint(node, Color(0.62, 0.08, 0.05))
				if it.get("loot", "") != "":
					rb.set_meta("loot", it.loot); rb.add_to_group("loot")
				add_child(rb)
			"none":
				node.position = p; node.rotation.y = rot; static_root.add_child(node)
			"trimesh":
				node.position = p; node.rotation.y = rot; static_root.add_child(node)
				if str(it.src) == "vic:VIC_house": _ramps()
				var body := StaticBody3D.new(); node.add_child(body)
				for mi in node.find_children("*", "MeshInstance3D", true, false) + ([node] if node is MeshInstance3D else []):
					var shape := (mi as MeshInstance3D).mesh.create_trimesh_shape()
					var cs := CollisionShape3D.new(); cs.shape = shape
					body.add_child(cs); cs.transform = _rel_xf(node, mi) if mi != node else Transform3D.IDENTITY
					var faces := shape.get_faces(); var xf: Transform3D = node.transform * cs.transform
					obstacles.append([xf, faces])
			_:
				var body := StaticBody3D.new(); body.position = p; body.rotation.y = rot
				var cs := CollisionShape3D.new(); var bs := BoxShape3D.new()
				bs.size = box.size * Vector3(0.96, 1, 0.96); cs.shape = bs; cs.position = box.get_center()
				if str(it.src).contains("lamp") or str(it.src).contains("flood"):
					# poles: collide with the post, not the arm's bounding box out over the road
					var pole := CylinderShape3D.new(); pole.radius = 0.18; pole.height = box.size.y; cs.shape = pole; cs.position = Vector3(0, box.size.y / 2, 0)
				body.add_child(cs); body.add_child(node); static_root.add_child(body)
				obstacles.append([Transform3D(Basis(Vector3.UP, rot), p), AABB(box.position * Vector3(0.96, 1, 0.96), box.size * Vector3(0.96, 1, 0.96))])
				if it.kind == "car":
					body.add_to_group("cars")
					_car_tint(node, float(it.get("tint", 0.5)))
				if it.get("light", false) and lights_budget > 0:
					lights_budget -= 1
					var l := OmniLight3D.new(); l.light_color = Color(1.0, 0.78, 0.5); l.light_energy = 2.2; l.omni_range = 16
					l.position = Vector3(0.55, 3.5, 0); l.shadow_enabled = false; body.add_child(l); l.add_to_group("street_lights")

func _ramps() -> void:
	## invisible ramps over the Hartwell house's staircase and porch steps (measured by tools/scan_vic), so feet don't snag
	for r in [[Vector3(37.5, 10.02, -35.0), Vector3(1.15, 0.12, 5.0), deg_to_rad(27.8)], [Vector3(37.5, 8.22, -25.5), Vector3(2.2, 0.12, 2.0), deg_to_rad(18.7)]]:
		var body := StaticBody3D.new(); var cs := CollisionShape3D.new(); var bs := BoxShape3D.new(); bs.size = r[1]; cs.shape = bs
		body.add_child(cs); body.position = r[0]; body.rotation.x = r[2]; static_root.add_child(body)
		obstacles.append([body.transform, AABB(-r[1] / 2, r[1])])

func _rel_xf(root: Node3D, n: Node) -> Transform3D:
	var xf := Transform3D.IDENTITY; var cur: Node = n
	while cur and cur != root:
		if cur is Node3D: xf = (cur as Node3D).transform * xf
		cur = cur.get_parent()
	return xf

func _tint(n: Node, c: Color) -> void:
	for mi in n.find_children("*", "MeshInstance3D", true, false):
		var m := mi as MeshInstance3D
		for s in m.mesh.get_surface_count():
			var base := m.mesh.surface_get_material(s)
			var nm: StandardMaterial3D = (base.duplicate() if base is StandardMaterial3D else StandardMaterial3D.new())
			nm.albedo_color = c; nm.roughness = 0.55
			m.set_surface_override_material(s, nm)

const CAR_PAINT := [Color(0.55, 0.06, 0.05), Color(0.08, 0.12, 0.2), Color(0.75, 0.74, 0.7), Color(0.12, 0.12, 0.13), Color(0.2, 0.3, 0.22), Color(0.6, 0.55, 0.45), Color(0.32, 0.34, 0.36)]
func _car_tint(n: Node, t: float) -> void:
	# Dull the paint, add grime: abandoned for weeks.
	var col: Color = CAR_PAINT[int(t * CAR_PAINT.size()) % CAR_PAINT.size()]
	for mi in n.find_children("*", "MeshInstance3D", true, false):
		var m := mi as MeshInstance3D
		for s in m.mesh.get_surface_count():
			var base := m.mesh.surface_get_material(s)
			if base is StandardMaterial3D:
				var nm: StandardMaterial3D = base.duplicate()
				var nmn := String(base.resource_name).to_lower()
				if nmn.contains("paint") or nmn.contains("body"):
					nm.albedo_color = col; nm.metallic = 0.4; nm.roughness = 0.62
				nm.roughness = maxf(nm.roughness, 0.45)
				m.set_surface_override_material(s, nm)

## ---------- forest: one MultiMesh per (tree kind, part, 128 m cell), trunks get Jolt cylinder colliders
func _build_forest() -> void:
	var groups := {}     # key "src|cx|cz" -> Array[Transform3D]
	var trunks := StaticBody3D.new(); trunks.name = "TreeTrunks"; add_child(trunks)
	for t in layout.trees:
		var src: String = t[0]
		var xf := Transform3D(Basis(Vector3.UP, t[4]).scaled(Vector3.ONE * float(t[5])), Vector3(t[1], height_at(t[1], t[3]) - 0.15, t[3]))
		var key := "%s|%d|%d" % [src, floori((t[1] + 512) / 128.0), floori((t[3] + 512) / 128.0)]
		if not groups.has(key): groups[key] = []
		groups[key].append(xf)
		if not (src.contains("Bush") or src.contains("Shrub")):
			var cs := CollisionShape3D.new(); var cyl := CylinderShape3D.new(); cyl.radius = 0.32 * float(t[5]); cyl.height = 4.0
			cs.shape = cyl; cs.position = xf.origin + Vector3.UP * 2.0; trunks.add_child(cs)
	for key in groups:
		var src: String = key.split("|")[0]
		var tmpl := lib_node(src)
		if tmpl == null: continue
		for mi in tmpl.find_children("*", "MeshInstance3D", true, false) + ([tmpl] if tmpl is MeshInstance3D else []):
			var m := mi as MeshInstance3D
			var rel := _rel_xf(tmpl, m) if m != tmpl else Transform3D.IDENTITY
			var mm := MultiMesh.new(); mm.transform_format = MultiMesh.TRANSFORM_3D; mm.mesh = m.mesh
			var arr: Array = groups[key]; mm.instance_count = arr.size()
			for i in arr.size(): mm.set_instance_transform(i, arr[i] * rel)
			var mmi := MultiMeshInstance3D.new(); mmi.multimesh = mm
			for s in m.mesh.get_surface_count():
				var sm := m.get_surface_override_material(s)
				if sm: mmi.set_surface_override_material(s, sm)
			mmi.visibility_range_end = 700.0
			mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
			add_child(mmi)

## ---------- grass: wind-blown blade clumps around town and roadsides (cells fade out with distance)
func _build_grass() -> void:
	var blade := _blade_mesh()
	var mat := ShaderMaterial.new(); mat.shader = load("res://shaders/grass.gdshader")
	var rng := RandomNumberGenerator.new(); rng.seed = 5
	var pads: Array = layout.pads
	var cell := 24.0
	for cz in range(-260, 260, int(cell)):
		for cx in range(-300, 240, int(cell)):
			var xfs := []
			for k in 170:
				var x := cx + rng.randf() * cell; var z := cz + rng.randf() * cell
				var h := height_at(x, z)
				if h < 2.5 or mask_at(x, z) != 0: continue
				var s := rng.randf_range(0.6, 1.25)
				xfs.append(Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(s, s * rng.randf_range(0.7, 1.3), s)), Vector3(x, h - 0.03, z)))
			if xfs.is_empty(): continue
			var mm := MultiMesh.new(); mm.transform_format = MultiMesh.TRANSFORM_3D; mm.mesh = blade; mm.instance_count = xfs.size()
			for i in xfs.size(): mm.set_instance_transform(i, xfs[i])
			var mmi := MultiMeshInstance3D.new(); mmi.multimesh = mm; mmi.material_override = mat
			mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mmi.visibility_range_end = 75.0; mmi.visibility_range_end_margin = 15.0
			mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
			add_child(mmi)

func _blade_mesh() -> ArrayMesh:
	var st := SurfaceTool.new(); st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rng := RandomNumberGenerator.new(); rng.seed = 9
	for b in 14:
		var ang := rng.randf() * TAU; var r := rng.randf() * 0.35
		var base := Vector3(cos(ang) * r, 0, sin(ang) * r)
		var h := rng.randf_range(0.35, 0.75); var w := 0.045
		var side := Vector3(cos(ang + 1.3), 0, sin(ang + 1.3)) * w
		var lean := Vector3(cos(ang), 0, sin(ang)) * rng.randf_range(0.05, 0.18)
		var v := [base - side, base + side, base + lean * 0.5 + Vector3.UP * h * 0.55 - side * 0.6, base + lean * 0.5 + Vector3.UP * h * 0.55 + side * 0.6, base + lean + Vector3.UP * h]
		var uv := [Vector2(0, 1), Vector2(1, 1), Vector2(0.1, 0.45), Vector2(0.9, 0.45), Vector2(0.5, 0)]
		for tri in [[0, 1, 2], [1, 3, 2], [2, 3, 4]]:
			for i in tri:
				st.set_uv(uv[i]); st.set_normal(Vector3.UP); st.add_vertex(v[i])
	return st.commit()

func _on_road(x: float, z: float, pad: float) -> bool:
	for r in layout.roads:
		var pts: Array = r.pts; var w: float = r.w * 0.5 + pad
		for i in range(0, pts.size() - 1):
			var a := Vector2(pts[i][0], pts[i][2]); var b := Vector2(pts[i + 1][0], pts[i + 1][2])
			if Geometry2D.get_closest_point_to_segment(Vector2(x, z), a, b).distance_to(Vector2(x, z)) < w: return true
	return false

func _on_pad(pads: Array, x: float, z: float) -> bool:
	for p in pads:
		var dx: float = x - p[0]; var dz: float = z - p[1]; var c := cos(p[4]); var s := sin(p[4])
		var lx := dx * c - dz * s; var lz := dx * s + dz * c
		if absf(lx) < p[2] + 0.5 and absf(lz) < p[3] + 0.5: return true
	return false

## ---------- navigation (Recast, repo 5, built into Godot): terrain + static colliders around town
func _bake_navmesh() -> void:
	var nm := NavigationMesh.new()
	nm.cell_size = 0.4; nm.cell_height = 0.2
	nm.agent_radius = 0.45; nm.agent_height = 1.8; nm.agent_max_climb = 0.6; nm.agent_max_slope = 42.0
	nm.region_min_size = 8.0
	nm.geometry_parsed_geometry_type = NavigationMesh.PARSED_GEOMETRY_STATIC_COLLIDERS
	nm.geometry_source_geometry_mode = NavigationMesh.SOURCE_GEOMETRY_ROOT_NODE_CHILDREN
	nm.filter_baking_aabb = AABB(Vector3(-NAV_RADIUS, -20, -NAV_RADIUS), Vector3(NAV_RADIUS * 2 - 40, 80, NAV_RADIUS * 2))
	# the bake takes a few seconds, so the result is cached per world layout (deaths reload the scene)
	var key := "user://nav_%s_%d.res" % [FileAccess.get_md5("res://terrain/layout.json").substr(0, 10), obstacles.size()]
	nav_region = NavigationRegion3D.new(); nav_region.name = "Nav"; add_child(nav_region)
	NavigationServer3D.map_set_cell_size(get_world_3d().navigation_map, nm.cell_size)
	NavigationServer3D.map_set_cell_height(get_world_3d().navigation_map, nm.cell_height)
	if ResourceLoader.exists(key):
		var cached = ResourceLoader.load(key)
		if cached is NavigationMesh and cached.get_polygon_count() > 100:
			nav_region.navigation_mesh = cached; print("NAV from cache, polys=", cached.get_polygon_count()); return
	var src := NavigationMeshSourceGeometryData3D.new()
	for o in obstacles:
		var xf: Transform3D = o[0]
		if o[1] is AABB:
			var b: AABB = o[1]; var bm := BoxMesh.new(); bm.size = b.size
			src.add_faces(bm.get_faces(), xf * Transform3D(Basis(), b.get_center()))
		else:
			src.add_faces(o[1], xf)
	# terrain faces at 2 m within the bake box
	var faces := PackedVector3Array()
	var step := 2.0
	var x0 := -NAV_RADIUS; var x1 := NAV_RADIUS - 40.0
	var zc := -NAV_RADIUS
	while zc < NAV_RADIUS:
		var xc := x0
		while xc < x1:
			var a := Vector3(xc, height_at(xc, zc), zc); var b := Vector3(xc + step, height_at(xc + step, zc), zc)
			var c := Vector3(xc, height_at(xc, zc + step), zc + step); var d := Vector3(xc + step, height_at(xc + step, zc + step), zc + step)
			if a.y > 0.4 or d.y > 0.4:
				faces.append_array([a, b, c, b, d, c])
			xc += step
		zc += step
	src.add_faces(faces, Transform3D.IDENTITY)
	var t0 := Time.get_ticks_msec()
	await get_tree().process_frame
	print("NAV faces=", faces.size() / 3, " obstacles=", obstacles.size(), " src_verts=", src.get_vertices().size())
	NavigationServer3D.bake_from_source_geometry_data(nm, src)
	print("NAV bake returned")
	nav_region.navigation_mesh = nm
	ResourceSaver.save(nm, key)
	print("NAV baked in ", Time.get_ticks_msec() - t0, " ms, polys=", nm.get_polygon_count())
