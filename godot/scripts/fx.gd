class_name Fx
extends RefCounted
## One-shot visual effects built from code: tracers, impact sparks and dust, blood sprays and splats,
## bullet-hole decals, explosions (fireball, smoke column, debris, shockwave light), positional one-shot sounds.

static var _cache := {}

static func radial_tex(inner: Color, outer: Color, size := 128) -> GradientTexture2D:
	var key := "r%s%s%d" % [inner, outer, size]
	if _cache.has(key): return _cache[key]
	var g := Gradient.new(); g.set_color(0, inner); g.set_color(1, outer)
	var t := GradientTexture2D.new(); t.gradient = g; t.fill = GradientTexture2D.FILL_RADIAL
	t.fill_from = Vector2(0.5, 0.5); t.fill_to = Vector2(1.0, 0.5); t.width = size; t.height = size
	_cache[key] = t; return t

static func _noise_blob(seed: int, col: Color, size := 128) -> ImageTexture:
	var key := "b%d%s" % [seed, col]
	if _cache.has(key): return _cache[key]
	var n := FastNoiseLite.new(); n.seed = seed; n.frequency = 0.06; n.fractal_octaves = 4
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	for y in size:
		for x in size:
			var d := Vector2(x - size / 2.0, y - size / 2.0).length() / (size / 2.0)
			var v := n.get_noise_2d(x, y) * 0.5 + 0.5
			var a := clampf((1.0 - d) * 2.2 + (v - 0.5) * 1.6 - 0.35, 0, 1)
			img.set_pixel(x, y, Color(col.r * (0.7 + v * 0.3), col.g * (0.7 + v * 0.3), col.b, a * col.a))
	img.generate_mipmaps()
	var t := ImageTexture.create_from_image(img); _cache[key] = t; return t

static func _mat(tex: Texture2D, additive := false, unshaded := true) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_texture = tex; m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	if additive: m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	if unshaded: m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES; m.vertex_color_use_as_albedo = true
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m

static func _burst(parent: Node3D, pos: Vector3, amount: int, life: float, pm: ParticleProcessMaterial, mat: Material, size: float) -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.amount = amount; p.lifetime = life; p.one_shot = true; p.explosiveness = 0.95
	p.process_material = pm
	var q := QuadMesh.new(); q.size = Vector2(size, size); q.material = mat; p.draw_pass_1 = q
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.visibility_aabb = AABB(Vector3(-20, -20, -20), Vector3(40, 40, 40))
	parent.add_child(p); p.global_position = pos; p.emitting = true
	p.get_tree().create_timer(life + 0.5).timeout.connect(p.queue_free)
	return p

static func _pm(dir: Vector3, spread: float, v0: float, v1: float, grav: float, col: Gradient, scale_curve := 1.0) -> ParticleProcessMaterial:
	var pm := ParticleProcessMaterial.new()
	pm.direction = dir; pm.spread = spread; pm.initial_velocity_min = v0; pm.initial_velocity_max = v1
	pm.gravity = Vector3(0, -grav, 0); pm.damping_min = 1.0; pm.damping_max = 3.0
	var ct := GradientTexture1D.new(); ct.gradient = col; pm.color_ramp = ct
	pm.scale_min = 0.6 * scale_curve; pm.scale_max = 1.4 * scale_curve
	pm.angle_min = 0; pm.angle_max = 360
	return pm

static func _grad(cols: Array) -> Gradient:
	var g := Gradient.new(); var offs := PackedFloat32Array(); var cs := PackedColorArray()
	for i in cols.size():
		offs.append(float(i) / max(cols.size() - 1, 1)); cs.append(cols[i])
	g.offsets = offs; g.colors = cs
	return g

static func tracer(parent: Node3D, a: Vector3, b: Vector3) -> void:
	if parent == null: return
	var len := a.distance_to(b)
	if len < 2.0: return
	var mi := MeshInstance3D.new(); var cyl := BoxMesh.new(); cyl.size = Vector3(0.012, 0.012, minf(len, 14.0))
	mi.mesh = cyl
	var m := StandardMaterial3D.new(); m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED; m.albedo_color = Color(1, 0.85, 0.5, 0.75)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA; m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD; mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	var dir := (b - a).normalized()
	mi.global_transform = Transform3D(Basis.looking_at(dir), a + dir * minf(len, 14.0) * 0.5)
	var tw := mi.create_tween(); tw.tween_property(mi, "global_position", b - dir * minf(len, 14.0) * 0.5, len / 700.0)
	tw.tween_callback(mi.queue_free)

static func impact(parent: Node3D, pos: Vector3, nrm: Vector3, hard: bool) -> void:
	if parent == null: return
	var dust := _grad([Color(0.5, 0.46, 0.4, 0.8), Color(0.45, 0.42, 0.38, 0.0)])
	_burst(parent, pos + nrm * 0.03, 10, 0.9, _pm(nrm, 25, 1.0, 3.0, 2.0, dust, 1.2), _mat(_noise_blob(3, Color(0.6, 0.56, 0.5)), false, false), 0.35)
	if hard:
		var spark := _grad([Color(1, 0.9, 0.6, 1), Color(1, 0.5, 0.1, 0)])
		var pm := _pm(nrm, 40, 4, 9, 9.8, spark, 0.25)
		_burst(parent, pos + nrm * 0.02, 8, 0.35, pm, _mat(radial_tex(Color(1, 0.9, 0.7), Color(1, 0.5, 0.1, 0)), true), 0.12)
	_decal(parent, pos, nrm, radial_tex(Color(0.05, 0.05, 0.05, 0.95), Color(0.15, 0.13, 0.12, 0.0), 64), 0.16, 40.0)

static func blood(parent: Node3D, pos: Vector3, nrm: Vector3, dir: Vector3, head: bool) -> void:
	if parent == null: return
	var g := _grad([Color(0.45, 0.02, 0.02, 0.95), Color(0.25, 0.01, 0.01, 0.0)])
	_burst(parent, pos, 26 if head else 14, 0.7, _pm(dir + nrm * 0.3, 30, 1.5, 4.5 if head else 3.0, 9.0, g, 0.5), _mat(_noise_blob(7, Color(0.6, 0.03, 0.03)), false, false), 0.22)
	# splat on the ground below
	var space := parent.get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(pos + dir * 0.2, pos + dir * 0.6 + Vector3.DOWN * 3.0, 1)
	var h := space.intersect_ray(q)
	if h: _decal(parent, h.position, h.normal, _noise_blob(11, Color(0.35, 0.02, 0.02, 0.95)), randf_range(0.5, 1.1) * (1.6 if head else 1.0), 60.0)

static func _decal(parent: Node3D, pos: Vector3, nrm: Vector3, tex: Texture2D, size: float, life: float) -> void:
	var d := Decal.new(); d.texture_albedo = tex; d.size = Vector3(size, 0.3, size)
	d.cull_mask = 1; d.upper_fade = 0.2; d.lower_fade = 0.2
	parent.add_child(d)
	var up := nrm.normalized()
	var side := up.cross(Vector3.FORWARD if absf(up.dot(Vector3.FORWARD)) < 0.9 else Vector3.RIGHT).normalized()
	d.global_transform = Transform3D(Basis(side, up, side.cross(up)).rotated(up, randf() * TAU), pos)
	parent.get_tree().create_timer(life).timeout.connect(d.queue_free)

static func explosion(parent: Node3D, pos: Vector3) -> void:
	if parent == null: return
	var fire := _grad([Color(1, 0.95, 0.75, 1), Color(1, 0.55, 0.12, 0.95), Color(0.45, 0.12, 0.03, 0.6), Color(0.1, 0.08, 0.07, 0)])
	var pm := _pm(Vector3.UP, 180, 3, 11, -1.5, fire, 3.5); pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE; pm.emission_sphere_radius = 0.8
	var fm := _mat(_noise_blob(21, Color(1, 0.8, 0.5)), true); _burst(parent, pos + Vector3.UP * 0.6, 48, 1.1, pm, fm, 1.4)
	var smoke := _grad([Color(0.18, 0.16, 0.15, 0.0), Color(0.16, 0.15, 0.14, 0.85), Color(0.3, 0.29, 0.28, 0.0)])
	var sp := _pm(Vector3.UP, 35, 2, 6, -2.2, smoke, 5.0); sp.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE; sp.emission_sphere_radius = 1.2
	sp.damping_min = 0.6; sp.damping_max = 1.2
	var s := _burst(parent, pos + Vector3.UP, 40, 6.0, sp, _mat(_noise_blob(33, Color(0.5, 0.48, 0.46)), false, false), 2.6); s.explosiveness = 0.55
	var deb := _grad([Color(0.15, 0.12, 0.1, 1), Color(0.1, 0.1, 0.1, 1)])
	_burst(parent, pos + Vector3.UP * 0.4, 30, 2.4, _pm(Vector3.UP, 70, 7, 17, 12, deb, 0.3), _mat(radial_tex(Color(0.2, 0.18, 0.15), Color(0.1, 0.1, 0.1, 0.9), 32), false, false), 0.15)
	var l := OmniLight3D.new(); l.light_color = Color(1, 0.6, 0.25); l.light_energy = 30; l.omni_range = 26; l.shadow_enabled = true
	parent.add_child(l); l.global_position = pos + Vector3.UP * 1.5
	var tw := l.create_tween(); tw.tween_property(l, "light_energy", 0.0, 0.9).set_ease(Tween.EASE_OUT); tw.tween_callback(l.queue_free)
	_decal(parent, pos, Vector3.UP, _noise_blob(41, Color(0.04, 0.035, 0.03, 0.95)), 5.5, 120.0)

static func sound_at(parent: Node3D, stream: AudioStream, pos: Vector3, db := 0.0, unit := 12.0) -> void:
	if parent == null: return
	var a := AudioStreamPlayer3D.new(); a.stream = stream; a.volume_db = db; a.unit_size = unit; a.max_distance = 400
	parent.add_child(a); a.global_position = pos; a.play()
	a.finished.connect(a.queue_free)
