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

func _model(file: String) -> Node3D:
	var ps := load("res://assets/models/harbor/%s.glb" % file) as PackedScene
	var n := ps.instantiate() as Node3D
	for mi in n.find_children("*", "MeshInstance3D", true, false): (mi as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	return n

func _solid(pos: Vector3, size: Vector3, rot := 0.0) -> void:
	# invisible collision (and a navmesh obstacle) under a visual model
	var body := StaticBody3D.new(); var cs := CollisionShape3D.new(); var bs := BoxShape3D.new(); bs.size = size
	cs.shape = bs; body.add_child(cs); body.position = pos; body.rotation.y = rot; add_child(body)
	wb.obstacles.append([Transform3D(Basis(Vector3.UP, rot), pos), AABB(-size / 2, size)])

func build(builder, h: Dictionary) -> void:
	wb = builder; name = "Harbor"
	var yard: Array = h.yard
	var x1: float = yard[2]; var z0: float = yard[1]; var z1: float = yard[3]; var hy: float = yard[4]
	# the yard: a poured concrete slab over the whole compound
	var slab := MeshInstance3D.new(); var pm := PlaneMesh.new(); pm.size = Vector2(x1 - float(yard[0]) + 0.4, z1 - z0 + 0.4); slab.mesh = pm
	var sm := StandardMaterial3D.new()
	sm.albedo_texture = load("res://assets/tex/yard_concrete_alb.jpg"); sm.normal_enabled = true; sm.normal_texture = load("res://assets/tex/yard_concrete_nrm.jpg")
	sm.roughness = 0.95; sm.albedo_color = Color(0.62, 0.62, 0.6); sm.uv1_scale = Vector3(pm.size.x / 4.0, pm.size.y / 4.0, 1); sm.normal_scale = 0.6
	slab.material_override = sm; slab.position = Vector3((x1 + float(yard[0])) / 2, hy + 0.025, (z0 + z1) / 2); add_child(slab)
	# quay wall: 6 m modules of capped concrete, mossy and tide-stained below, bollards on the cap, a ladder and tyre fenders every fourth
	var zz := z0 - 12.0; var k := 0
	while zz < z1 + 10.0:
		var q := _model("quay_ladder" if k % 4 == 2 else "quay_seg"); q.position = Vector3(x1 + 0.1, hy, zz + 3.0); add_child(q)
		zz += 6.0; k += 1
	_solid(Vector3(x1 - 0.45, hy - 5.0, (z0 + z1) / 2), Vector3(1.2, 10.0, z1 - z0 + 24.0))
	# piers: 4 m timber modules from the quay out over the water, the last with the ladder, cleats and the lamp
	for p in h.piers:
		var px: float = p[0]; var pz: float = p[1]; var ln: float = p[2]
		var n := int(ln / 4.0)
		for i in n:
			var seg := _model("pier_end" if i == n - 1 else "pier_seg"); seg.position = Vector3(px + i * 4.0, DECK_Y, pz)
			seg.rotation.y = 0.0 if i % 2 == 0 else 0.0; add_child(seg)
		_solid(Vector3(px + n * 2.0, DECK_Y - 0.15, pz), Vector3(n * 4.0, 0.3, 3.6))
		var lamp := OmniLight3D.new(); lamp.light_color = Color(1, 0.8, 0.55); lamp.light_energy = 1.6; lamp.omni_range = 9
		lamp.position = Vector3(px + n * 4.0 + 0.2, DECK_Y + 3.8, pz - 1.5); lamp.add_to_group("street_lights"); add_child(lamp)
	# boats: real models (a working trawler and a sport-fishing cruiser), each riding its own swell
	var kinds := ["trawler", "cruiser", "trawler", "cruiser"]
	var draft := {"trawler": 1.15, "cruiser": 1.5}
	for i in h.boats.size():
		var b: Array = h.boats[i]; var kind: String = b[3] if b.size() > 3 else kinds[i % kinds.size()]
		var boat := _model(kind)
		boat.position = Vector3(b[0], SEA_Y - draft[kind], b[1]); boat.rotation.y = float(b[2]) + PI / 2; add_child(boat)
		var deck := StaticBody3D.new(); var cs := CollisionShape3D.new(); var bs := BoxShape3D.new()
		bs.size = Vector3(4.0 if kind == "cruiser" else 3.6, 1.0, 13.0 if kind == "cruiser" else 10.0)
		cs.shape = bs; deck.add_child(cs); deck.position = Vector3(b[0], SEA_Y + 0.6, b[1]); deck.rotation.y = boat.rotation.y; add_child(deck)
		boats.append([boat, boat.transform, float(i) * 1.7])
	_lighthouse(Vector2(h.lighthouse[0], h.lighthouse[1]))

func _lighthouse(at: Vector2) -> void:
	var base_y: float = wb.height_at(at.x, at.y)
	var lh := Node3D.new(); lh.name = "Lighthouse"; lh.position = Vector3(at.x, base_y - 0.3, at.y); add_child(lh)
	lh.add_child(_model("lighthouse"))
	var body := StaticBody3D.new(); var cs := CollisionShape3D.new(); var sh := CylinderShape3D.new(); sh.radius = 2.3; sh.height = 20.0
	cs.shape = sh; cs.position.y = 10.0; body.add_child(cs); lh.add_child(body)
	beam = Node3D.new(); beam.position = Vector3(0, 21.6, 0); lh.add_child(beam)
	for s in [0.0, PI]:
		var sp := SpotLight3D.new(); sp.rotation.y = s; sp.spot_range = 260; sp.spot_angle = 7; sp.light_energy = 14
		sp.light_color = Color(1.0, 0.9, 0.7); sp.shadow_enabled = false; sp.spot_attenuation = 0.6; beam.add_child(sp)
		var cone := MeshInstance3D.new(); var cm := CylinderMesh.new(); cm.top_radius = 0.5; cm.bottom_radius = 9.0; cm.height = 90; cm.radial_segments = 16
		cone.mesh = cm; cone.rotation = Vector3(-PI / 2, s, 0); cone.position = Vector3(0, 0, -45).rotated(Vector3.UP, s)
		var cmat := StandardMaterial3D.new(); cmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED; cmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		cmat.albedo_color = Color(1.0, 0.92, 0.7, 0.016); cmat.cull_mode = BaseMaterial3D.CULL_DISABLED; cmat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		cone.material_override = cmat; cone.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; beam.add_child(cone)
	beam.visible = beam_on
	var keep := OmniLight3D.new(); keep.light_color = Color(1, 0.85, 0.55); keep.light_energy = 3; keep.omni_range = 14; keep.position = Vector3(0, 21.6, 0); lh.add_child(keep)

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
