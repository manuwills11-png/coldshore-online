extends RigidBody3D
## Drivable car on Jolt: a raycast-suspension vehicle. Each wheel is a ray with a spring and damper; tyres push the body
## forward (rear-wheel drive), resist sliding sideways up to a grip limit (so you can drift on the handbrake), and steer
## less at speed. Runs the dead over, takes damage, smokes when badly hurt, carries up to four people.

signal destroyed
const WB := preload("res://scripts/world_builder.gd")

var model: Node3D
var box: AABB
var wheels: Array = []          # {pos (local), front, contact, comp, steer}
var steer := 0.0
var throttle := 0.0
var brake := 0.0
var handbrake := false
var driver: Node = null
var hp := 100.0
var engine_on := false
var max_speed := 42.0           # m/s (~150 km/h); set per model
var power := 9000.0             # N at the rear axle
var grip := 1.25
var rest := 0.45
var spring_k := 0.0
var damp := 0.0
var audio_engine: AudioStreamPlayer3D
var audio_skid: AudioStreamPlayer3D
var audio_hit: AudioStreamPlayer3D
var smoke: GPUParticles3D
var lights: Array = []
var seats: Array = []           # local transforms; seat 0 is the driver
var riders: Array = []
var ram: Area3D
var cam_pivot: Node3D
var cam: Camera3D
var cam_yaw := 0.0
var cam_mode := 0               # 0 chase, 1 hood
var slip := 0.0

func setup(mdl: Node3D, kind := "") -> void:
	model = mdl
	add_child(model)
	box = WB.aabb_of(model)
	if box.size.x > box.size.z:          # converted cars face +X: turn them to face -Z (Godot forward)
		model.rotation.y = PI / 2
		box = Transform3D(Basis(Vector3.UP, PI / 2), Vector3.ZERO) * box
	var c := box.get_center()
	model.position -= Vector3(c.x, box.position.y, c.z)
	box.position -= Vector3(c.x, box.position.y, c.z)
	if kind.contains("lambo"): max_speed = 70.0; power = 16000.0; grip = 1.45
	elif kind.contains("suv") or kind.contains("van") or kind.contains("s10") or kind.contains("pickup"): max_speed = 38.0; power = 11000.0; grip = 1.1
	elif kind.contains("police") or kind.contains("gls"): max_speed = 50.0; power = 12000.0; grip = 1.3

func _ready() -> void:
	add_to_group("vehicles")
	mass = 1450.0
	collision_layer = 1; collision_mask = 1 | 2
	center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	center_of_mass = Vector3(0, 0.2, 0)
	can_sleep = true; continuous_cd = true
	angular_damp = 0.6; linear_damp = 0.05
	var cs := CollisionShape3D.new(); var bs := BoxShape3D.new()
	var body_h := maxf(box.size.y - 0.45, 0.6)
	bs.size = Vector3(box.size.x * 0.94, body_h, box.size.z * 0.96); cs.shape = bs; cs.position = Vector3(0, 0.45 + body_h / 2, 0)
	add_child(cs)
	var hw := box.size.x / 2 - 0.28; var hl := box.size.z / 2 - 0.75
	for p in [Vector3(-hw, 0.55, -hl), Vector3(hw, 0.55, -hl), Vector3(-hw, 0.55, hl), Vector3(hw, 0.55, hl)]:
		wheels.append({"pos": p, "front": p.z < 0, "contact": false, "comp": 0.0, "prev": 0.0})
	spring_k = mass * 9.8 / 4.0 / 0.16        # sags 16 cm at rest
	damp = 2.0 * sqrt(spring_k * mass / 4.0) * 0.45
	var sx := box.size.x * 0.22; var sy := 0.55; var sz := box.size.z
	seats = [Transform3D(Basis(), Vector3(-sx, sy, -sz * 0.06)), Transform3D(Basis(), Vector3(sx, sy, -sz * 0.06)), Transform3D(Basis(), Vector3(-sx, sy, sz * 0.18)), Transform3D(Basis(), Vector3(sx, sy, sz * 0.18)), Transform3D(Basis(), Vector3(0, sy + 0.25, sz * 0.36))]
	riders.resize(seats.size())
	audio_engine = AudioStreamPlayer3D.new(); audio_engine.stream = load("res://assets/sfx/engine.wav"); audio_engine.unit_size = 14; audio_engine.volume_db = -6; add_child(audio_engine)
	audio_skid = AudioStreamPlayer3D.new(); audio_skid.stream = load("res://assets/sfx/skid.wav"); audio_skid.unit_size = 14; add_child(audio_skid)
	audio_hit = AudioStreamPlayer3D.new(); audio_hit.stream = load("res://assets/sfx/flesh.wav"); audio_hit.unit_size = 14; audio_hit.max_polyphony = 3; add_child(audio_hit)
	for wav in [audio_engine.stream, audio_skid.stream]:
		(wav as AudioStreamWAV).loop_mode = AudioStreamWAV.LOOP_FORWARD; (wav as AudioStreamWAV).loop_end = (wav as AudioStreamWAV).data.size() / 2
	for s in [-1, 1]:
		var hl_ := SpotLight3D.new(); hl_.light_energy = 0; hl_.spot_range = 45; hl_.spot_angle = 30; hl_.shadow_enabled = s < 0
		hl_.light_color = Color(1, 0.95, 0.85); hl_.position = Vector3(s * box.size.x * 0.35, 0.8, -box.size.z / 2); add_child(hl_); lights.append(hl_)
	ram = Area3D.new(); ram.collision_layer = 0; ram.collision_mask = 4
	var rs := CollisionShape3D.new(); var rb := BoxShape3D.new(); rb.size = Vector3(box.size.x + 0.4, 1.4, box.size.z + 0.6); rs.shape = rb; rs.position.y = 1.0
	ram.add_child(rs); add_child(ram); ram.body_entered.connect(_ram)
	cam_pivot = Node3D.new(); add_child(cam_pivot)
	cam = Camera3D.new(); cam.fov = 70; cam.near = 0.1; cam.far = 1600; cam_pivot.add_child(cam)
	contact_monitor = true; max_contacts_reported = 4
	body_entered.connect(_crash)

func _physics_process(dt: float) -> void:
	var st := get_world_3d().direct_space_state
	var fwd := -global_basis.z
	var v_f := linear_velocity.dot(fwd)
	var speed := linear_velocity.length()
	var grounded := 0
	for w in wheels:
		var o: Vector3 = global_transform * w.pos
		var q := PhysicsRayQueryParameters3D.create(o, o - global_basis.y * (rest + 0.3), 1)
		q.exclude = [get_rid()]
		var hit := st.intersect_ray(q)
		if hit.is_empty():
			w.contact = false; w.comp = 0.0; continue
		grounded += 1
		w.contact = true
		var dist: float = o.distance_to(hit.position) - 0.3
		var comp := clampf(rest - dist, 0.0, rest)
		var comp_v: float = (comp - w.prev) / dt; w.prev = comp; w.comp = comp
		var n: Vector3 = hit.normal
		var fs := maxf(spring_k * comp + damp * comp_v, 0.0)
		var at: Vector3 = hit.position - global_position
		apply_force(n * fs, at)
		# tyre directions
		var wf := fwd
		if w.front: wf = fwd.rotated(global_basis.y, steer)
		var wr := wf.cross(n).normalized()
		var pv: Vector3 = linear_velocity + angular_velocity.cross(at)
		var lat := pv.dot(wr)
		var g := grip * (0.35 if handbrake and not w.front else 1.0)
		var max_f := fs * g * 1.6
		var f_lat := clampf(-lat * mass / 4.0 / dt * 0.25, -max_f, max_f)
		apply_force(wr * f_lat, at)
		var f_long := 0.0
		if not w.front and engine_on:
			var top_k := clampf(1.0 - absf(v_f) / max_speed, 0.0, 1.0)
			f_long += throttle * power / 2.0 * (top_k if throttle * v_f >= 0 else 1.0)
		var vlong := pv.dot(wf)
		if brake > 0.0: f_long -= signf(vlong) * minf(brake * mass * 9.0 / 4.0, absf(vlong) * mass / 4.0 / dt)
		if handbrake and not w.front: f_long -= signf(vlong) * minf(mass * 6.0 / 4.0, absf(vlong) * mass / 4.0 / dt)
		f_long -= vlong * 18.0          # rolling resistance
		apply_force(wf * clampf(f_long, -max_f * 1.2, max_f * 1.2), at)
		slip = maxf(slip, absf(lat))
	# anti-roll bars: resist the body leaning in corners
	for pair in [[0, 1], [2, 3]]:
		var a: Dictionary = wheels[pair[0]]; var b: Dictionary = wheels[pair[1]]
		var ar: float = (a.comp - b.comp) * spring_k * 1.4
		if a.contact: apply_force(global_basis.y * ar, global_basis * a.pos)
		if b.contact: apply_force(-global_basis.y * ar, global_basis * b.pos)
	# air drag and a little downforce
	apply_central_force(-linear_velocity * speed * 0.42 - global_basis.y * speed * speed * 0.8)
	if grounded == 0: angular_velocity *= 0.995
	# sounds
	var rpm := clampf(absf(v_f) / max_speed * 3.0, 0.0, 1.0)
	audio_engine.pitch_scale = 0.6 + rpm * 1.4 + throttle * 0.15
	if engine_on and not audio_engine.playing: audio_engine.play()
	if not engine_on and audio_engine.playing: audio_engine.stop()
	var skid := slip > 3.5 and grounded > 0 and speed > 5.0
	if skid and not audio_skid.playing: audio_skid.play()
	elif not skid and audio_skid.playing: audio_skid.stop()
	audio_skid.volume_db = clampf(-20 + slip * 1.5, -20, 0)
	slip *= 0.6
	for i in riders.size():
		var r = riders[i]
		if r and is_instance_valid(r): r.global_transform = global_transform * seats[i]
	if smoke: smoke.emitting = hp < 35.0

func drive_input(dt: float) -> void:
	## called every frame while the player is driving
	var t := float(Input.is_key_pressed(KEY_W)) - float(Input.is_key_pressed(KEY_S))
	var v_f := linear_velocity.dot(-global_basis.z)
	throttle = 0.0; brake = 0.0
	if t > 0:
		if v_f < -1.0: brake = 1.0
		else: throttle = 1.0
	elif t < 0:
		if v_f > 1.0: brake = 1.0
		else: throttle = -0.6
	handbrake = Input.is_key_pressed(KEY_SPACE)
	var want := float(Input.is_key_pressed(KEY_A)) - float(Input.is_key_pressed(KEY_D))
	var max_steer := lerpf(0.6, 0.14, clampf(absf(v_f) / 35.0, 0, 1))
	steer = move_toward(steer, want * max_steer, dt * (2.5 if want != 0 else 4.0))
	# chase camera: lags behind, pulls back and widens with speed, never through walls
	var speed := linear_velocity.length()
	cam_yaw = lerp_angle(cam_yaw, rotation.y, minf(dt * 3.0, 1.0))
	if cam_mode == 0:
		var dist := 6.2 + speed * 0.05
		var target := global_position + Vector3.UP * 1.3
		var want_pos := target + Basis(Vector3.UP, cam_yaw) * Vector3(0, 1.4, dist)
		var q := PhysicsRayQueryParameters3D.create(target, want_pos, 1); q.exclude = [get_rid()]
		var hit := get_world_3d().direct_space_state.intersect_ray(q)
		if hit: want_pos = hit.position + (target - want_pos).normalized() * 0.3
		cam.global_position = cam.global_position.lerp(want_pos, minf(dt * 9.0, 1.0)) if cam.global_position.distance_to(want_pos) < 15 else want_pos
		cam.look_at(target + (-global_basis.z) * 3.0)
	else:
		cam.global_transform = global_transform * Transform3D(Basis(), Vector3(-box.size.x * 0.18, 1.25, -box.size.z * 0.05))
	cam.fov = lerpf(cam.fov, 70.0 + clampf(speed - 15.0, 0, 30) * 0.4, minf(dt * 3, 1))

func set_lights(on: bool) -> void:
	for l in lights: l.light_energy = 5.0 if on else 0.0

func seat(i: int) -> Transform3D:
	return global_transform * seats[i]

func _ram(body: Node3D) -> void:
	if not body.has_method("take_hit") or body.get("state") == null: return
	var spd := linear_velocity.length()
	if spd < 4.0: return
	var dir := (body.global_position - global_position).normalized()
	body.take_hit(spd * 9.0, body.global_position + Vector3.UP * 1.0, dir, driver if driver else self)
	if body.has_method("blast") and body.state == body.S.DEAD:
		body.velocity = (dir + Vector3.UP * 0.6) * spd * 0.7
	audio_hit.pitch_scale = randf_range(0.8, 1.1); audio_hit.play()
	damage(spd * 0.35)
	linear_velocity *= 0.93

func _crash(_b: Node) -> void:
	var spd := linear_velocity.length()
	if spd > 9.0: damage((spd - 9.0) * 1.5)

func damage(n: float) -> void:
	hp = maxf(hp - n, 0.0)
	if hp < 35.0 and smoke == null:
		smoke = GPUParticles3D.new(); smoke.amount = 40; smoke.lifetime = 2.5
		var pm := ParticleProcessMaterial.new(); pm.direction = Vector3.UP; pm.spread = 20; pm.initial_velocity_min = 1; pm.initial_velocity_max = 2.5; pm.gravity = Vector3(0, 0.6, 0)
		pm.scale_min = 0.8; pm.scale_max = 2.0
		var g := Gradient.new(); g.colors = PackedColorArray([Color(0.2, 0.2, 0.2, 0.6), Color(0.3, 0.3, 0.3, 0)]); g.offsets = PackedFloat32Array([0, 1])
		var gt := GradientTexture1D.new(); gt.gradient = g; pm.color_ramp = gt
		smoke.process_material = pm
		var qm := QuadMesh.new(); qm.size = Vector2(1, 1)
		var m := StandardMaterial3D.new(); m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA; m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES; m.vertex_color_use_as_albedo = true
		m.albedo_texture = Fx.radial_tex(Color(1, 1, 1, 1), Color(1, 1, 1, 0)); qm.material = m; smoke.draw_pass_1 = qm
		smoke.position = Vector3(0, 1.0, -box.size.z * 0.4); add_child(smoke)
	if hp <= 0.0:
		engine_on = false; destroyed.emit()
