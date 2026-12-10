extends Node3D
## Harbor Union compound extras, built from layout.harbor: the quay wall, timber piers, moored boats that ride the swell,
## and the Cold Point lighthouse with a sweeping beam. Everything here is procedural (no models), so it costs nothing to ship.

var wb                      # the world builder (for height_at and the navmesh obstacle list)
var boats: Array = []       # [node, base transform, phase]
var beam: Node3D
var beam_on := false
var t := 0.0

const DECK_Y := 2.85
const SEA_Y := -0.2

func _mat(c: Color, rough := 0.9, metal := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new(); m.albedo_color = c; m.roughness = rough; m.metallic = metal
	return m

func _box(parent: Node3D, size: Vector3, pos: Vector3, mat: Material, collide := true, rot := 0.0) -> MeshInstance3D:
	var mi := MeshInstance3D.new(); var bm := BoxMesh.new(); bm.size = size; mi.mesh = bm
	mi.material_override = mat; mi.position = pos; mi.rotation.y = rot; parent.add_child(mi)
	if collide:
		var body := StaticBody3D.new(); var cs := CollisionShape3D.new(); var bs := BoxShape3D.new(); bs.size = size
		cs.shape = bs; body.add_child(cs); mi.add_child(body)
		wb.obstacles.append([Transform3D(Basis(Vector3.UP, rot), pos), AABB(-size / 2, size)])
	return mi

func _cyl(parent: Node3D, r_top: float, r_bot: float, h: float, pos: Vector3, mat: Material, collide := false) -> MeshInstance3D:
	var mi := MeshInstance3D.new(); var cm := CylinderMesh.new(); cm.top_radius = r_top; cm.bottom_radius = r_bot; cm.height = h
	cm.radial_segments = 20; mi.mesh = cm; mi.material_override = mat; mi.position = pos; parent.add_child(mi)
	if collide:
		var body := StaticBody3D.new(); var cs := CollisionShape3D.new(); var sh := CylinderShape3D.new(); sh.radius = maxf(r_top, r_bot); sh.height = h
		cs.shape = sh; body.add_child(cs); mi.add_child(body)
		wb.obstacles.append([Transform3D(Basis(), pos), AABB(Vector3(-sh.radius, -h / 2, -sh.radius), Vector3(sh.radius * 2, h, sh.radius * 2))])
	return mi

func build(builder, h: Dictionary) -> void:
	wb = builder; name = "Harbor"
	var concrete := _mat(Color(0.42, 0.42, 0.40)); var wet := _mat(Color(0.22, 0.23, 0.22), 0.6)
	var wood := _mat(Color(0.33, 0.25, 0.18)); var post := _mat(Color(0.17, 0.14, 0.11))
	var yard: Array = h.yard
	var x1: float = yard[2]; var z0: float = yard[1]; var z1: float = yard[3]
	# quay wall: the yard ends in a vertical concrete face dropping into the bay, with a dark wet band at the waterline
	_box(self, Vector3(1.6, 10.0, z1 - z0 + 24), Vector3(x1 + 0.2, -2.05, (z0 + z1) / 2), concrete)
	_box(self, Vector3(1.65, 1.2, z1 - z0 + 24), Vector3(x1 + 0.2, SEA_Y + 0.3, (z0 + z1) / 2), wet, false)
	for zz in range(int(z0) - 10, int(z1) + 12, 6):            # bollards along the edge
		_cyl(self, 0.18, 0.22, 0.6, Vector3(x1 - 0.2, 3.3, zz), _mat(Color(0.12, 0.12, 0.13), 0.5, 0.6))
	# piers: [x start, z centre, length]
	for p in h.piers:
		var px: float = p[0]; var pz: float = p[1]; var ln: float = p[2]
		_box(self, Vector3(ln, 0.3, 3.6), Vector3(px + ln / 2, DECK_Y - 0.15, pz), wood)
		for i in range(int(ln / 0.9)):                       # plank seams so it reads as boards up close
			_box(self, Vector3(0.05, 0.02, 3.6), Vector3(px + 0.45 + i * 0.9, DECK_Y + 0.005, pz), post, false)
		var xx := px + 2.0
		while xx < px + ln:
			for s in [-1.75, 1.75]:
				_cyl(self, 0.16, 0.18, 8.0, Vector3(xx, DECK_Y - 4.0, pz + s), post, true)
			xx += 4.0
		for s in [-1.85, 1.85]:                              # low rope rails on the outer half
			_box(self, Vector3(ln * 0.5, 0.06, 0.06), Vector3(px + ln * 0.75, DECK_Y + 0.9, pz + s), post, false)
	# boats: [x, z, yaw] — small fishing boats and a skiff, each riding its own swell
	var hull_cols := [Color(0.62, 0.12, 0.10), Color(0.12, 0.25, 0.42), Color(0.85, 0.85, 0.80), Color(0.2, 0.35, 0.25)]
	for i in h.boats.size():
		var b: Array = h.boats[i]
		var boat := Node3D.new(); boat.position = Vector3(b[0], SEA_Y, b[1]); boat.rotation.y = b[2]; add_child(boat)
		var big: bool = i != 3
		var L: float = 9.0 if big else 5.0; var W: float = 3.0 if big else 1.8
		_hull(boat, L, W, 1.3 if big else 0.8, _mat(hull_cols[i % 4], 0.7))
		_box(boat, Vector3(L * 0.86, 0.08, W * 0.8), Vector3(0, 0.95 if big else 0.5, 0), wood, false)
		if big:
			_box(boat, Vector3(2.4, 1.8, 2.2), Vector3(-0.8, 1.9, 0), _mat(Color(0.88, 0.88, 0.84)), false)
			_box(boat, Vector3(2.45, 0.6, 2.25), Vector3(-0.8, 2.3, 0), _mat(Color(0.12, 0.16, 0.2), 0.2, 0.3), false)
			_cyl(boat, 0.06, 0.08, 4.0, Vector3(-0.8, 4.4, 0), post)
			_box(boat, Vector3(1.6, 0.06, 0.06), Vector3(-0.8, 5.6, 0), post, false)
		# solid deck so you can step aboard from the pier (doesn't bob with the visual hull, which is fine at this amplitude)
		var deck := StaticBody3D.new(); var cs := CollisionShape3D.new(); var bs := BoxShape3D.new(); bs.size = Vector3(L * 0.9, 1.0, W * 0.9)
		cs.shape = bs; deck.add_child(cs); deck.position = boat.position + Vector3(0, (0.95 if big else 0.5) - 0.5, 0); deck.rotation.y = b[2]; add_child(deck)
		boats.append([boat, boat.transform, float(i) * 1.7])
	_lighthouse(Vector2(h.lighthouse[0], h.lighthouse[1]))

func _hull(parent: Node3D, L: float, W: float, H: float, mat: Material) -> void:
	# a simple boat hull: flat transom at +z of the local length axis (x), pointed bow at -x, tapering keel
	var st := SurfaceTool.new(); st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var top: Array = [Vector3(-L / 2, H, 0), Vector3(-L * 0.25, H, -W / 2), Vector3(L / 2, H, -W / 2), Vector3(L / 2, H, W / 2), Vector3(-L * 0.25, H, W / 2)]
	var bot: Array = [Vector3(-L / 2 + 0.6, -0.3, 0), Vector3(-L * 0.2, -0.5, -W * 0.25), Vector3(L / 2, -0.3, -W * 0.3), Vector3(L / 2, -0.3, W * 0.3), Vector3(-L * 0.2, -0.5, W * 0.25)]
	for i in 5:
		var j := (i + 1) % 5
		st.add_vertex(top[i]); st.add_vertex(top[j]); st.add_vertex(bot[j])
		st.add_vertex(top[i]); st.add_vertex(bot[j]); st.add_vertex(bot[i])
	for i in range(1, 4):                                    # bottom
		st.add_vertex(bot[0]); st.add_vertex(bot[i + 1]); st.add_vertex(bot[i])
	st.generate_normals()
	var mi := MeshInstance3D.new(); mi.mesh = st.commit(); mi.material_override = mat
	(mat as StandardMaterial3D).cull_mode = BaseMaterial3D.CULL_DISABLED
	parent.add_child(mi)

func _lighthouse(at: Vector2) -> void:
	var base_y: float = wb.height_at(at.x, at.y)
	var lh := Node3D.new(); lh.name = "Lighthouse"; lh.position = Vector3(at.x, base_y, at.y); add_child(lh)
	var white := _mat(Color(0.9, 0.9, 0.86)); var red := _mat(Color(0.6, 0.1, 0.08))
	_cyl(lh, 2.6, 3.4, 2.0, Vector3(0, 0.6, 0), _mat(Color(0.35, 0.35, 0.33)), true)
	for i in 4:                                              # banded tower
		_cyl(lh, 2.6 - (i + 1) * 0.25, 2.6 - i * 0.25, 4.0, Vector3(0, 3.6 + i * 4.0, 0), white if i % 2 == 0 else red, i == 0)
	_cyl(lh, 2.2, 2.2, 0.25, Vector3(0, 17.7, 0), _mat(Color(0.1, 0.1, 0.1), 0.5, 0.7))
	var glass := _mat(Color(1.0, 0.92, 0.6), 0.1); glass.emission_enabled = true; glass.emission = Color(1.0, 0.85, 0.5); glass.emission_energy_multiplier = 2.5
	_cyl(lh, 1.3, 1.3, 2.0, Vector3(0, 18.8, 0), glass)
	_cyl(lh, 0.2, 1.6, 1.2, Vector3(0, 20.4, 0), red)
	beam = Node3D.new(); beam.position = Vector3(0, 18.8, 0); lh.add_child(beam)
	for s in [0.0, PI]:
		var sp := SpotLight3D.new(); sp.rotation.y = s; sp.spot_range = 260; sp.spot_angle = 7; sp.light_energy = 14
		sp.light_color = Color(1.0, 0.9, 0.7); sp.shadow_enabled = false; sp.spot_attenuation = 0.6; beam.add_child(sp)
		# a soft visible cone so the sweep reads at night even without volumetric fog
		var cone := MeshInstance3D.new(); var cm := CylinderMesh.new(); cm.top_radius = 0.6; cm.bottom_radius = 9.0; cm.height = 90; cm.radial_segments = 16
		cone.mesh = cm; cone.rotation = Vector3(-PI / 2, s, 0); cone.position = Vector3(0, 0, -45).rotated(Vector3.UP, s)
		var cmat := StandardMaterial3D.new(); cmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED; cmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		cmat.albedo_color = Color(1.0, 0.92, 0.7, 0.016); cmat.cull_mode = BaseMaterial3D.CULL_DISABLED; cmat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		cone.material_override = cmat; cone.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; beam.add_child(cone)
	beam.visible = beam_on
	var keep := OmniLight3D.new(); keep.light_color = Color(1, 0.85, 0.55); keep.light_energy = 3; keep.omni_range = 14; keep.position = Vector3(0, 18.8, 0); lh.add_child(keep)

## The story can kill the light (the crystal is dead) or bring it back.
func set_beam(on: bool) -> void:
	beam_on = on
	if beam: beam.visible = on

func _process(dt: float) -> void:
	t += dt
	if beam and beam_on: beam.rotation.y += dt * 0.5
	for b in boats:
		var n: Node3D = b[0]; var base: Transform3D = b[1]; var ph: float = b[2]
		n.transform = base
		n.position.y = base.origin.y + sin(t * 0.9 + ph) * 0.12
		n.rotate_object_local(Vector3.FORWARD, sin(t * 0.7 + ph) * 0.05)
		n.rotate_object_local(Vector3.RIGHT, sin(t * 0.55 + ph * 1.3) * 0.025)
