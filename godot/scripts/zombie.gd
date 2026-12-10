extends CharacterBody3D
## A zombie: real rigged model (Idle, Shamble, Run, Attack, Death, HitReact, Alert, Feed), Recast navmesh pathing with
## RVO avoidance (crowds don't pile into each other), sight + hearing, headshots, stagger, and sleeping when far away.

enum S { IDLE, WANDER, FEED, ALERT, CHASE, ATTACK, STAGGER, DEAD }

var kind := "ZA"
var zid := 0
var puppet := false             # co-op: on non-host screens zombies only show what the host's simulation says
var nsnaps: Array = []          # [server_ms, pos, yaw]
var near_d := 0.0               # distance to the nearest player, from the last think
var last_hit_by := 0            # co-op: player id that last hit us (for kill credit)
var dirty := true
var held := false               # story: frozen during a cutscene
var scripted := false           # story: moved by the scene itself
var aware := 0.0                # stealth: 0..1, alerts at 1
var suspicious := false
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

func setup(k: String, p: Vector3, plr: Node3D, run: bool, id := 0) -> void:
	kind = k; position = p; home = p; target = plr; runner = run; zid = id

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
	state = s; state_t = 0.0; dirty = true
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
	if state == S.DEAD or puppet: return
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
	if puppet:
		# not ours to simulate: the host applies it and the result comes back in its updates
		Net.send_host({"k": "zhit", "i": zid, "d": dmg, "y": local_y, "v": [dir.x, dir.y, dir.z]})
		return {"killed": false, "head": head, "remote": true}
	if from and from.get("id") != null: last_hit_by = int(from.get("id"))
	elif from and from.is_in_group("player"): last_hit_by = Net.my_id
	hp -= dmg * (4.0 if head else (0.65 if local_y < 0.9 else 1.0))
	velocity += dir * (1.5 if head else 0.8)
	if asleep: _wake()
	if hp <= 0:
		_die(dir)
		get_node("/root/Game").zombie_killed(self, last_hit_by, head)
		return {"killed": true, "head": head}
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

func net_state(t: float, p: Vector3, ry: float, st: int, alive: bool) -> void:
	nsnaps.append([t, p, ry]); while nsnaps.size() > 8: nsnaps.pop_front()
	if asleep: _wake()
	if not alive and state != S.DEAD:
		_die(Vector3.ZERO)
	elif alive and st != state and state != S.DEAD:
		set_state(st as S)

func _puppet(dt: float) -> void:
	state_t += dt
	if nsnaps.is_empty(): return
	var t := Net.server_ms() - 110.0
	var a: Array = nsnaps[0]; var b: Array = nsnaps[nsnaps.size() - 1]
	var pos: Vector3; var ry: float
	if t <= a[0]: pos = a[1]; ry = a[2]
	elif t >= b[0]: pos = b[1]; ry = b[2]
	else:
		for i in range(nsnaps.size() - 1, 0, -1):
			if nsnaps[i - 1][0] <= t: a = nsnaps[i - 1]; b = nsnaps[i]; break
		var k: float = (t - a[0]) / maxf(b[0] - a[0], 1.0)
		pos = (a[1] as Vector3).lerp(b[1], k); ry = lerp_angle(a[2], b[2], k)
	global_position = global_position.lerp(pos, minf(dt * 20.0, 1.0)); rotation.y = lerp_angle(rotation.y, ry, minf(dt * 15.0, 1.0))

func become_host_sim() -> void:
	puppet = false; nsnaps.clear()
	if state != S.DEAD: set_physics_process(true); think_t = 0.0

func _physics_process(dt: float) -> void:
	if puppet:
		_puppet(dt); return
	if held:
		velocity.x = 0; velocity.z = 0
		if not is_on_floor(): velocity.y -= gravity * dt
		move_and_slide(); return
	state_t += dt
	if not is_on_floor(): velocity.y -= gravity * dt
	if state == S.DEAD:
		velocity.x = move_toward(velocity.x, 0, dt * 6); velocity.z = move_toward(velocity.z, 0, dt * 6)
		move_and_slide()
		if state_t > 2.5 and is_on_floor(): set_physics_process(false)
		return
	var pd := global_position.distance_to(target.global_position) if is_instance_valid(target) else 999.0
	# Sleep far away: no physics, no animation. Woken by distance or noise.
	if near_d > 140.0 and state != S.CHASE:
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
			if state == S.CHASE and pd < 1.45 and target.health > 0 and not target.get("down"): set_state(S.ATTACK)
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
	var pre := global_position
	move_and_slide()
	if is_on_floor() and is_on_wall() and want.length() > 0.3 and Vector2(global_position.x - pre.x, global_position.z - pre.z).length() < want.length() * dt * 0.5:
		var fwd := Vector3(want.x, 0, want.z).normalized() * 0.15
		if not test_move(global_transform, Vector3.UP * 0.4) and not test_move(global_transform.translated(Vector3.UP * 0.4), fwd):
			global_position += Vector3.UP * 0.4 + fwd; apply_floor_snap()

func _face(p: Vector3, k: float) -> void:
	var d := p - global_position; d.y = 0
	if d.length() < 0.05: return
	var a := atan2(-d.x, -d.z)
	rotation.y = lerp_angle(rotation.y, a, clampf(k, 0, 1))

func _pick_target() -> void:
	## nearest standing player (this machine's or a teammate's)
	var best: Node3D = null; var bd := 1e9; near_d = 1e9
	for p in get_tree().get_nodes_in_group("players") + get_tree().get_nodes_in_group("npcs"):
		var d: float = global_position.distance_to(p.global_position)
		if p.is_in_group("players"): near_d = minf(near_d, d)
		if p.health <= 0 or p.get("down") or p.get("dead"): continue
		if p.is_in_group("npcs") and (p.vis_mult <= 0.0 or state not in [S.CHASE, S.ATTACK]): continue
		if d < bd: bd = d; best = p
	if best and (best != target or not is_instance_valid(target)):
		if not is_instance_valid(target) or state != S.ATTACK: target = best

func _think(pd: float) -> void:
	_pick_target()
	if not is_instance_valid(target): return
	pd = global_position.distance_to(target.global_position)
	var sees := false
	var vis: float = target.get("vis_mult") if target.get("vis_mult") != null else 1.0
	var sight: float = 38.0 * vis * (get_node("/root/Game").sight_mult if get_node_or_null("/root/Game") else 1.0)
	if pd < sight and target.health > 0:
		var to := (target.global_position - global_position).normalized()
		var fwd := -global_basis.z
		if fwd.dot(to) > -0.2 or pd < 3.0:
			var q := PhysicsRayQueryParameters3D.create(global_position + Vector3.UP * 1.6, target.global_position + Vector3.UP * 1.2, 1)
			sees = get_world_3d().direct_space_state.intersect_ray(q).is_empty()
	# hearing footsteps (sprinting is loud, crouch-walking is nearly silent)
	var heard_steps: bool = target.get("noise_r") != null and pd < float(target.noise_r)
	if state in [S.IDLE, S.FEED, S.WANDER]:
		# awareness builds before they commit: close and in plain view is instant, far or half-hidden takes a while
		if sees: aware += (1.0 - pd / maxf(sight, 1.0)) * 2.2 + (0.6 if pd < 4.0 else 0.0)
		elif heard_steps: aware += 0.35
		else: aware = maxf(aware - 0.15, 0.0)
		suspicious = aware > 0.25
		if aware >= 1.0:
			aware = 0.0; suspicious = false; last_seen = target.global_position; set_state(S.ALERT); return
		if heard_steps and not sees and state != S.WANDER:
			agent.target_position = target.global_position; set_state(S.WANDER); return   # go and look
		if suspicious:
			_face(target.global_position, 1.0); return
		sees = false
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
