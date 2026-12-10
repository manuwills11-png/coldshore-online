extends CharacterBody3D
## A story character. Scripted when a scene needs them (walk_to, face, pose), otherwise a companion who follows you,
## keeps quiet while you sneak (the dead don't notice companions until a fight starts), fights when one does,
## goes down when hurt badly and waits for you to pick them up (hold E). June patches you up when you're hurt.

var who := "ELI"
var pname := ""
var model_name := "ELI"
var armed := true
var gun_dmg := 30.0
var gun_rate := 0.9
var gun_sfx := "pistol"
var health := 100.0
var down := false
var dead := false
var mode := "script"       # script | follow | hold
var slot := 0
var talking := false
var force_anim := ""
var model: Node3D
var anim: AnimationPlayer
var agent: NavigationAgent3D
var goal = null              # Vector3 while walking somewhere
var goal_run := false
var face_to = null
var vis_mult := 0.0          # zombies only see companions once a fight is on
var noise_r := 0.0
var fire_t := 0.0
var heal_cd := 20.0
var bark_cd := 0.0
var cur := ""
var gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity")
var audio: AudioStreamPlayer3D
var flash: OmniLight3D
var game: Node
var safe_vel := Vector3.ZERO
var stuck_t := 0.0
var riding = null            # the vehicle this character is sitting in
const TINTS := {"ELI": {"hair": Color(0.95, 0.88, 0.8), "worksuit": Color(0.5, 0.47, 0.4), "boots": Color(0.7, 0.62, 0.55)}}
var face_meshes: Array = []   # meshes carrying the ARKit shapes (body, lashes, brows, teeth, tongue)
var _blink_t := 2.0
var _blink := 0.0
var _jaw := 0.0
var _look := Vector2.ZERO
var _look_t := 1.0
var _shape := 0.0

func setup(w: String, mdl := "", is_armed := true) -> void:
	who = w; model_name = mdl if mdl != "" else w; armed = is_armed

func _ready() -> void:
	game = get_node("/root/Game")
	pname = {"ELI": "Eli", "REY": "Reyes", "JUN": "June", "MIA": "Mia", "TOM": "Tom", "KES": "Kessler", "DAR": "Dara", "TEO": "Teo"}.get(who, who)
	add_to_group("npcs")
	collision_layer = 2; collision_mask = 1
	var cs := CollisionShape3D.new(); var cap := CapsuleShape3D.new(); cap.radius = 0.3; cap.height = 1.75; cs.shape = cap; cs.position.y = 0.88; add_child(cs)
	var hi := "res://assets/models/chars/%s.glb" % model_name.to_lower()
	if ResourceLoader.exists(hi):
		# new-generation character (MPFB body, ARKit face shapes, 53-bone rig)
		model = (load(hi) as PackedScene).instantiate(); add_child(model); model.rotation.y = PI
		load("res://scripts/char_look.gd").dress(model, TINTS.get(model_name, {}))
		for mi in model.find_children("*", "MeshInstance3D", true, false):
			if (mi as MeshInstance3D).find_blend_shape_by_name("jawOpen") >= 0: face_meshes.append(mi)
	else:
		model = (load("res://assets/models/people_%s.glb" % model_name) as PackedScene).instantiate(); add_child(model); model.rotation.y = PI
	anim = model.find_child("AnimationPlayer", true, false)
	for a in ["Idle", "Walk", "Run", "Aim", "Talk", "Down", "Sit", "Heal"]:
		if anim and anim.has_animation(a): anim.get_animation(a).loop_mode = Animation.LOOP_LINEAR
	agent = NavigationAgent3D.new(); agent.radius = 0.4; agent.path_desired_distance = 0.7; agent.target_desired_distance = 0.6
	agent.avoidance_enabled = true; agent.max_speed = 5.5; agent.velocity_computed.connect(func(v): safe_vel = v); add_child(agent)
	audio = AudioStreamPlayer3D.new(); audio.unit_size = 20; add_child(audio)
	flash = OmniLight3D.new(); flash.light_color = Color(1, 0.7, 0.35); flash.omni_range = 7; flash.light_energy = 0; flash.position = Vector3(0.2, 1.4, -0.6); add_child(flash)
	_play("Idle")
	if armed: _hand_gun.call_deferred()

func _hand_gun() -> void:
	## a real gun in the right hand (Reyes carries the AKM, everyone else a pistol)
	var wb = game.world
	var src := "wpn_real:R_akm" if who == "REY" else "wpn_real:R_m9"
	var length := 0.82 if who == "REY" else 0.22
	for s in model.find_children("*", "Skeleton3D", true, false):
		var bone: int = (s as Skeleton3D).find_bone("Hand.R")
		if bone < 0: bone = (s as Skeleton3D).find_bone("hand_r")
		if bone < 0: break
		var ba := BoneAttachment3D.new(); ba.bone_idx = bone; s.add_child(ba)
		var m: Node3D = wb.clone_of(src)
		if m == null: break
		var box: AABB = wb.aabb_of(m); var sc: float = length / maxf(box.size.x, 0.01)
		m.scale = Vector3.ONE * sc; m.position = -box.get_center() * sc
		var holder := Node3D.new(); holder.add_child(m); holder.rotation = Vector3(0, PI / 2, PI / 2); ba.add_child(holder)
		break

func _play(a: String, blend := 0.2) -> void:
	if a == cur or anim == null or not anim.has_animation(a): return
	cur = a; anim.play(a, blend)

func walk_to(p: Vector3, run := false) -> void:
	goal = p; goal_run = run; agent.target_position = p

func arrive() -> void:
	## await npc.arrive()
	while goal != null: await get_tree().process_frame

func place(p: Vector3, yaw: float) -> void:
	global_position = p; rotation.y = yaw; velocity = Vector3.ZERO; goal = null

func face(p: Vector3) -> void:
	var d := p - global_position; d.y = 0
	if d.length() > 0.01: rotation.y = atan2(-d.x, -d.z)

func hurt(amount: float, from: Vector3) -> void:
	if down or dead: return
	health -= amount
	if bark_cd <= 0: bark_cd = 4.0
	if health <= 0:
		health = 0; down = true; goal = null
		_bark({"ELI": "x_e_help", "REY": "x_r_hurt", "JUN": "x_j_hurt"}.get(who, ""))

func revived() -> void:
	down = false; health = 60.0
	if who == "ELI": _bark("x_e_ty")

func _bark(id: String) -> void:
	if id != "" and game.director: game.director.bark(id)

func _set_face(name_: String, v: float) -> void:
	for m in face_meshes:
		var i: int = (m as MeshInstance3D).find_blend_shape_by_name(name_)
		if i >= 0: (m as MeshInstance3D).set_blend_shape_value(i, v)

func _process(dt: float) -> void:
	## a living face: blinks, small eye darts, and a syllable-paced jaw with changing lip shapes while speaking
	if face_meshes.is_empty() or not visible: return
	_blink_t -= dt
	if _blink_t <= 0.0: _blink = 1.0; _blink_t = randf_range(2.2, 5.5) * (0.6 if talking else 1.0)
	_blink = maxf(_blink - dt * 7.0, 0.0)
	var b := sin(_blink * PI)
	_set_face("eyeBlinkLeft", b); _set_face("eyeBlinkRight", b)
	_look_t -= dt
	if _look_t <= 0.0: _look = Vector2(randf_range(-0.25, 0.25), randf_range(-0.12, 0.1)); _look_t = randf_range(0.6, 2.5)
	_set_face("eyeLookOutLeft", maxf(-_look.x, 0)); _set_face("eyeLookInRight", maxf(-_look.x, 0))
	_set_face("eyeLookInLeft", maxf(_look.x, 0)); _set_face("eyeLookOutRight", maxf(_look.x, 0))
	_set_face("eyeLookUpLeft", maxf(_look.y, 0)); _set_face("eyeLookUpRight", maxf(_look.y, 0))
	_set_face("eyeLookDownLeft", maxf(-_look.y, 0)); _set_face("eyeLookDownRight", maxf(-_look.y, 0))
	var t := Time.get_ticks_msec() / 1000.0
	var target := 0.0
	if talking:
		target = clampf(0.18 + 0.22 * sin(t * 11.0) + 0.12 * sin(t * 17.3 + 1.0) + 0.08 * sin(t * 5.1), 0.0, 0.55)
		_shape = 0.5 + 0.5 * sin(t * 3.7)
	_jaw = lerpf(_jaw, target, minf(dt * 18.0, 1.0))
	_set_face("jawOpen", _jaw * 0.8); _set_face("mouthClose", 0.0)
	_set_face("mouthFunnel", _jaw * 0.6 * _shape); _set_face("mouthStretchLeft", _jaw * 0.4 * (1.0 - _shape)); _set_face("mouthStretchRight", _jaw * 0.4 * (1.0 - _shape))
	_set_face("browInnerUp", 0.15 * _jaw if talking else 0.0)

func _physics_process(dt: float) -> void:
	if riding:
		velocity = Vector3.ZERO; _play("Sit"); return
	if not is_on_floor(): velocity.y -= gravity * dt
	fire_t -= dt; heal_cd -= dt; bark_cd -= dt
	flash.light_energy = maxf(flash.light_energy - dt * 70.0, 0)
	vis_mult = 1.0 if game.combat else 0.0
	if down:
		velocity.x = 0; velocity.z = 0; move_and_slide(); _play("Down"); return
	var want := Vector3.ZERO
	var plr: Node3D = game.player
	if goal == null and mode == "follow" and plr:
		# formation: a loose arc behind the player, wider while fighting
		var back := plr.global_basis.z; var right := plr.global_basis.x
		var offs := [Vector3(-1.6, 0, 2.2), Vector3(1.7, 0, 2.6), Vector3(0, 0, 3.6), Vector3(-2.6, 0, 3.8)]
		var o: Vector3 = offs[slot % offs.size()] * (1.3 if game.combat else 1.0)
		var tgt: Vector3 = plr.global_position + right * o.x + back * o.z
		var d := global_position.distance_to(tgt)
		if d > 1.4:
			if agent.target_position.distance_to(tgt) > 1.0: agent.target_position = tgt
			var nxt := agent.get_next_path_position(); var dir := nxt - global_position; dir.y = 0
			var spd := 5.2 if d > 7.0 or plr.velocity.length() > 4.5 else 2.4
			if plr.get("crouch") and plr.crouch > 0.5 and d < 10.0: spd = 1.8
			if dir.length() > 0.05: want = dir.normalized() * spd
		if d > 45.0 and not _seen_by(plr):
			global_position = tgt; velocity = Vector3.ZERO
	elif goal != null:
		var d2: float = Vector2(global_position.x - goal.x, global_position.z - goal.z).length()
		if d2 < 0.7:
			goal = null
		else:
			var nxt := agent.get_next_path_position(); var dir := nxt - global_position; dir.y = 0
			if agent.is_navigation_finished() or dir.length() < 0.05: dir = goal - global_position; dir.y = 0
			want = dir.normalized() * (4.8 if goal_run else 1.8)
			stuck_t = stuck_t + dt if velocity.length() < 0.2 else 0.0
			if stuck_t > 4.0: global_position = goal; goal = null; stuck_t = 0.0
	agent.velocity = want
	var v := safe_vel if want != Vector3.ZERO else want
	velocity.x = lerpf(velocity.x, v.x, minf(dt * 10, 1)); velocity.z = lerpf(velocity.z, v.z, minf(dt * 10, 1))
	var pre := global_position
	move_and_slide()
	if is_on_floor() and is_on_wall() and want.length() > 0.3 and Vector2(global_position.x - pre.x, global_position.z - pre.z).length() < want.length() * dt * 0.6:
		var fwd := Vector3(want.x, 0, want.z).normalized() * 0.18
		if not test_move(global_transform, Vector3.UP * 0.45) and not test_move(global_transform.translated(Vector3.UP * 0.45), fwd):
			global_position += Vector3.UP * 0.45 + fwd; apply_floor_snap()
	var sp := Vector2(velocity.x, velocity.z).length()
	var target_z = _combat_target() if armed and mode != "script" else null
	if target_z:
		face(target_z.global_position)
		_play("Aim")
		if fire_t <= 0: _fire(target_z)
	elif sp > 0.3:
		rotation.y = lerp_angle(rotation.y, atan2(-velocity.x, -velocity.z), minf(dt * 8, 1))
		_play("Run" if sp > 3.5 else "Walk")
	else:
		if face_to != null: face(face_to)
		_play(force_anim if force_anim != "" else ("Talk" if talking else "Idle"))
	if who == "JUN" and mode == "follow" and heal_cd <= 0 and plr.health < 45 and not game.combat and plr.global_position.distance_to(global_position) < 5.0:
		heal_cd = 50.0; _heal(plr)

func _heal(plr: Node3D) -> void:
	_bark("x_j_heal")
	await get_tree().create_timer(2.5).timeout
	plr.health = minf(100.0, plr.health + 45.0); plr.hud_changed.emit()
	_bark("x_j_healed")

func _seen_by(plr: Node3D) -> bool:
	var to := global_position - plr.global_position
	return (-plr.cam.global_basis.z).dot(to.normalized()) > 0.3

func _combat_target():
	if not game.combat: return null
	var best = null; var bd := 30.0
	for z in game.zombies:
		if not is_instance_valid(z) or z.state == z.S.DEAD or z.held: continue
		var d: float = global_position.distance_to(z.global_position)
		if d < bd and z.state in [z.S.CHASE, z.S.ATTACK, z.S.ALERT, z.S.STAGGER]:
			bd = d; best = z
	return best

func _fire_at_point(p: Vector3) -> void:
	## scripted shot (cutscenes)
	audio.stream = game.player.sfx[gun_sfx]; audio.play(); flash.light_energy = 5.0
	_play("Fire", 0.05)
	var from := global_position + Vector3.UP * 1.45
	Fx.tracer(game.fx, from - global_basis.z * 0.5, p)
	Fx.blood(game.fx, p, (from - p).normalized(), (p - from).normalized(), true)
	game.noise(global_position, 80.0)

func _fire(z: Node3D) -> void:
	fire_t = gun_rate * randf_range(0.8, 1.3)
	var from := global_position + Vector3.UP * 1.45
	var to: Vector3 = z.global_position + Vector3.UP * randf_range(1.0, 1.65)
	var q := PhysicsRayQueryParameters3D.create(from, to, 1 | 4); q.exclude = [get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	audio.stream = game.player.sfx[gun_sfx]; audio.pitch_scale = randf_range(0.95, 1.08); audio.play()
	flash.light_energy = 4.0
	Fx.tracer(game.fx, from - global_basis.z * 0.5, hit.position if hit else to)
	if hit and hit.collider == z and randf() < 0.75:
		var res: Dictionary = z.take_hit(gun_dmg, hit.position, (to - from).normalized(), self)
		Fx.blood(game.fx, hit.position, hit.normal, (to - from).normalized(), res.get("head", false))
		if res.get("killed", false) and randf() < 0.35:
			_bark({"ELI": "x_e_got", "REY": "x_r_down", "JUN": "x_j_done"}.get(who, ""))
	game.noise(global_position, 40.0)
