extends CharacterBody3D
## A zombie: real rigged model (Idle, Shamble, Run, Attack, Death, HitReact, Alert, Feed), Recast navmesh pathing with
## RVO avoidance (crowds don't pile into each other), sight + hearing, headshots, stagger, and sleeping when far away.

enum S { IDLE, WANDER, FEED, ALERT, CHASE, ATTACK, STAGGER, DEAD }

var kind := "ZA"
var state := S.IDLE
var hp := 100.0
var runner := false
var speed := 1.3
var target: Node3D
var model: Node3D
var anim: AnimationPlayer
var agent: NavigationAgent3D
var gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity")
var think_t := 0.0
var state_t := 0.0
var attack_hit := false
var groan_t := 0.0
var voice: AudioStreamPlayer3D
var home := Vector3.ZERO
var head_y := 1.55
var asleep := false
var safe_vel := Vector3.ZERO
var last_seen := Vector3.ZERO
var heard := false

static var groans: Array = []

func setup(k: String, p: Vector3, plr: Node3D, run: bool) -> void:
	kind = k; position = p; home = p; target = plr; runner = run

func _ready() -> void:
	add_to_group("zombies")
	collision_layer = 4; collision_mask = 1 | 2 | 4
	var cs := CollisionShape3D.new(); var cap := CapsuleShape3D.new(); cap.radius = 0.32; cap.height = 1.75
	cs.shape = cap; cs.position.y = 0.88; add_child(cs)
	var ps: PackedScene = load("res://assets/models/zombie_%s.glb" % kind)
	model = ps.instantiate(); add_child(model)
	var s := randf_range(0.93, 1.07); model.scale = Vector3.ONE * s; head_y = 1.5 * s
	model.rotation.y = PI          # model faces +Z; the body faces -Z
	for mi in model.find_children("*", "MeshInstance3D", true, false):
		(mi as MeshInstance3D).visibility_range_end = 240.0
	anim = model.find_child("AnimationPlayer", true, false)
	for a in ["Idle", "Shamble", "Run", "Feed"]:
		if anim.has_animation(a): anim.get_animation(a).loop_mode = Animation.LOOP_LINEAR
	agent = NavigationAgent3D.new()
	agent.radius = 0.42; agent.height = 1.8; agent.path_desired_distance = 0.8; agent.target_desired_distance = 1.0
	agent.avoidance_enabled = true; agent.neighbor_distance = 6.0; agent.max_neighbors = 8; agent.time_horizon_agents = 1.2
	agent.max_speed = 5.0
	agent.velocity_computed.connect(func(v): safe_vel = v)
	add_child(agent)
	voice = AudioStreamPlayer3D.new(); voice.unit_size = 6; voice.max_distance = 70; voice.volume_db = -4; add_child(voice)
	if groans.is_empty():
		for i in 6: groans.append(load("res://assets/sfx/groan%d.wav" % i))
	hp = 100.0 if not runner else 70.0
	speed = randf_range(1.0, 1.5) if not runner else randf_range(4.2, 5.0)
	groan_t = randf_range(2, 12)
	set_state(S.FEED if randf() < 0.3 else S.IDLE)
	think_t = randf() * 0.5

func set_state(s: S) -> void:
	state = s; state_t = 0.0
	match s:
		S.IDLE: _play("Idle", 0.4)
		S.FEED: _play("Feed", 0.4)
		S.WANDER: _play("Shamble", 0.3)
		S.ALERT:
			_play("Alert", 0.15)
			_groan(1.15)
		S.CHASE: _play("Run" if runner else "Shamble", 0.25)
		S.ATTACK:
			attack_hit = false; _play("Attack", 0.12)
		S.STAGGER: _play("HitReact", 0.05)
		S.DEAD: _play("Death", 0.1)

func _play(a: String, blend: float) -> void:
	if anim and anim.has_animation(a):
		anim.play(a, blend)
		if a == "Shamble": anim.speed_scale = speed / 1.25
		elif a == "Run": anim.speed_scale = speed / 4.6
		else: anim.speed_scale = 1.0

func _groan(pitch := 1.0) -> void:
	voice.stream = groans[randi() % groans.size()]; voice.pitch_scale = pitch * randf_range(0.85, 1.12); voice.play()

func hear(pos: Vector3, loud: float) -> void:
	if state == S.DEAD: return
	var d := global_position.distance_to(pos)
	if d < loud and state != S.CHASE and state != S.ATTACK:
		last_seen = pos; heard = true
		if asleep: _wake()
		set_state(S.ALERT)

func _wake() -> void:
	asleep = false; set_physics_process(true); anim.active = true; anim.process_mode = Node.PROCESS_MODE_INHERIT

func take_hit(dmg: float, pos: Vector3, dir: Vector3, from: Node3D) -> Dictionary:
	if state == S.DEAD: return {"killed": false}
	var local_y := pos.y - global_position.y
	var head := local_y > head_y - 0.05
	hp -= dmg * (4.0 if head else (0.65 if local_y < 0.9 else 1.0))
	velocity += dir * (1.5 if head else 0.8)
	if asleep: _wake()
	if hp <= 0:
		_die(dir); return {"killed": true, "head": head}
	last_seen = from.global_position
	if state != S.ATTACK and randf() < (0.6 if dmg > 25 else 0.3):
		set_state(S.STAGGER)
	elif state != S.CHASE and state != S.ATTACK and state != S.STAGGER:
		set_state(S.CHASE)
	return {"killed": false, "head": head}

func blast(center: Vector3, power: float) -> void:
	var d := global_position.distance_to(center)
	if d > power: return
	var f := 1.0 - d / power
	take_hit(220.0 * f, global_position + Vector3.UP, (global_position - center).normalized(), self)
	velocity += ((global_position - center).normalized() + Vector3.UP * 0.8) * 9.0 * f

func _die(dir: Vector3) -> void:
	set_state(S.DEAD)
	collision_layer = 0
	velocity = dir * 1.5 + Vector3.UP * 0.5
	voice.stop()
	model.rotation.y = PI + randf_range(-0.3, 0.3)
	get_tree().create_timer(45.0).timeout.connect(_fade_out)

func _fade_out() -> void:
	var tw := create_tween(); tw.tween_property(self, "position:y", position.y - 0.8, 3.0); tw.tween_callback(queue_free)

func _physics_process(dt: float) -> void:
	state_t += dt
	if not is_on_floor(): velocity.y -= gravity * dt
	if state == S.DEAD:
		velocity.x = move_toward(velocity.x, 0, dt * 6); velocity.z = move_toward(velocity.z, 0, dt * 6)
		move_and_slide()
		if state_t > 2.5 and is_on_floor(): set_physics_process(false)
		return
	var pd := global_position.distance_to(target.global_position)
	# Sleep far away: no physics, no animation. Woken by distance or noise.
	if pd > 140.0 and state != S.CHASE:
		asleep = true; set_physics_process(false); anim.active = false; return
	think_t -= dt
	if think_t <= 0:
		think_t = 0.25 if state == S.CHASE else 0.6
		_think(pd)
	groan_t -= dt
	if groan_t <= 0:
		groan_t = randf_range(4, 14) if state != S.CHASE else randf_range(2, 5)
		if pd < 60: _groan()
	var want := Vector3.ZERO
	match state:
		S.WANDER, S.CHASE:
			if not agent.is_navigation_finished():
				var nxt := agent.get_next_path_position()
				var d := nxt - global_position; d.y = 0
				if d.length() > 0.05: want = d.normalized() * (speed if state == S.CHASE else speed * 0.6)
			elif state == S.WANDER: set_state(S.IDLE)
			if state == S.CHASE and pd < 1.45 and target.health > 0: set_state(S.ATTACK)
		S.ATTACK:
			_face(target.global_position, dt * 8)
			if state_t > 0.45 and not attack_hit:
				attack_hit = true
				if pd < 1.9: target.hurt(randf_range(10, 16) * (1.3 if runner else 1.0), global_position)
			if state_t > 1.0: set_state(S.CHASE if pd > 1.4 else S.ATTACK)
		S.STAGGER:
			if state_t > 0.55: set_state(S.CHASE)
		S.ALERT:
			_face(last_seen, dt * 5)
			if state_t > 0.9: set_state(S.CHASE)
	agent.velocity = want
	var v := safe_vel if agent.avoidance_enabled and want != Vector3.ZERO else want
	velocity.x = lerpf(velocity.x, v.x, minf(dt * 8, 1)); velocity.z = lerpf(velocity.z, v.z, minf(dt * 8, 1))
	if want.length() > 0.1: _face(global_position + velocity, dt * 6)
	move_and_slide()

func _face(p: Vector3, k: float) -> void:
	var d := p - global_position; d.y = 0
	if d.length() < 0.05: return
	var a := atan2(-d.x, -d.z)
	rotation.y = lerp_angle(rotation.y, a, clampf(k, 0, 1))

func _think(pd: float) -> void:
	var sees := false
	if pd < 38.0 and target.health > 0:
		var to := (target.global_position - global_position).normalized()
		var fwd := -global_basis.z
		if fwd.dot(to) > -0.2 or pd < 6.0:
			var q := PhysicsRayQueryParameters3D.create(global_position + Vector3.UP * 1.6, target.global_position + Vector3.UP * 1.4, 1)
			sees = get_world_3d().direct_space_state.intersect_ray(q).is_empty()
	if sees: last_seen = target.global_position
	match state:
		S.IDLE, S.FEED:
			if sees: set_state(S.ALERT)
			elif state_t > randf_range(4, 10):
				var r := home + Vector3(randf_range(-12, 12), 0, randf_range(-12, 12))
				agent.target_position = r; set_state(S.WANDER)
		S.WANDER:
			if sees: set_state(S.ALERT)
			elif state_t > 14: set_state(S.IDLE)
		S.CHASE:
			agent.target_position = target.global_position if sees or pd < 12 else last_seen
			if not sees and pd > 55 and global_position.distance_to(last_seen) < 2.5:
				home = global_position; set_state(S.IDLE)
