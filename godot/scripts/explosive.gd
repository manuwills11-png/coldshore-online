extends RigidBody3D
## Red fuel barrel: Jolt rigid body that explodes after a few hits: shoves every nearby body, kills or flings
## zombies, hurts the player by distance, and sets off other barrels close by (chain reactions).

var hp := 30.0
var gone := false

func take_hit(dmg: float, pos: Vector3, dir: Vector3, from: Node3D) -> Dictionary:
	apply_impulse(dir * dmg * 0.3, pos - global_position)
	if not Net.is_host():         # co-op: the host decides when it goes up, then tells everyone
		Net.send_host({"k": "bhit", "i": int(get_meta("iid", -1)), "d": dmg})
		return {"killed": false, "barrel": true}
	hp -= dmg
	if hp <= 0 and not gone:
		get_tree().create_timer(randf_range(0.05, 0.18)).timeout.connect(explode)
	return {"killed": false, "barrel": true}

func explode(from_net := false) -> void:
	if gone: return
	gone = true
	if Net.online() and Net.is_host() and not from_net: Net.send_all({"k": "boom", "i": int(get_meta("iid", -1))})
	var c := global_position
	var game := get_node("/root/Game")
	Fx.explosion(game.fx, c)
	Fx.sound_at(game.fx, load("res://assets/sfx/explosion.wav"), c, 6.0, 40.0)
	game.noise(c, 160.0)
	var space := get_world_3d().direct_space_state
	var q := PhysicsShapeQueryParameters3D.new(); var sph := SphereShape3D.new(); sph.radius = 10.0
	q.shape = sph; q.transform = Transform3D(Basis(), c); q.collision_mask = 2 | 4
	q.exclude = [get_rid()]
	var hits := space.intersect_shape(q, 96)
	q.collision_mask = 1; q.collide_with_areas = false
	for r in space.intersect_shape(q, 96):
		if r.collider is RigidBody3D: hits.append(r)
	for r in hits:
		var o: Object = r.collider
		if o is RigidBody3D:
			var d: Vector3 = (o as RigidBody3D).global_position - c
			var f := clampf(1.0 - d.length() / 10.0, 0, 1)
			(o as RigidBody3D).apply_central_impulse((d.normalized() + Vector3.UP * 0.6) * f * 55.0 * (o as RigidBody3D).mass / 20.0)
			if o.has_method("explode") and f > 0.3 and Net.is_host(): o.take_hit(100.0, (o as Node3D).global_position, d.normalized(), self)
		elif o.has_method("blast"):
			if Net.is_host(): o.blast(c, 9.0)     # zombies are simulated on the host; others see the result
		elif o.is_in_group("player") and not o.is_in_group("remote_players"):
			var d2: float = (o as Node3D).global_position.distance_to(c)
			o.hurt(clampf(1.0 - d2 / 10.0, 0, 1) * 85.0, c)
	var p = game.player
	if p: p.shake = maxf(p.shake, clampf(1.6 - p.global_position.distance_to(c) / 30.0, 0, 1.6))
	queue_free()
