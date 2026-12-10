extends CharacterBody3D
## First-person survivor: movement with stamina, head bob, lean-free sway; three real guns (M9, AKM, Remington 870)
## with recoil, ADS, reloads, muzzle flash, tracers, impacts and blood; health with a damage vignette.

signal shot_fired(pos: Vector3, loudness: float)
signal died
signal hud_changed
signal net_shot(d: Dictionary)

const BLEED := 45.0

const WALK := 3.6
const SPRINT := 6.4
const CROUCH := 1.9
const JUMP := 4.6
const ACCEL := 11.0
const AIR_ACCEL := 2.5
const MOUSE_SENS := 0.0022

var gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity")
var health := 100.0
var stamina := 1.0
var dead := false
var down := false         # co-op: health ran out, waiting for a teammate to pick you up
var bleed := 0.0
var revive_t := 0.0       # how long you've been holding E on a downed teammate
var revive_target: Node3D
var respawn_t := 0.0
var id := 0
var frozen := false        # story: no control during cutscenes and notes
var vis_mult := 1.0        # how easily the dead see you (crouching, sprinting, torch at night)
var noise_r := 6.0         # footsteps carry this far
var has_torch := true
var owned := [true, true, true]
var limp := 0.0            # story: hurt from the crash
var driving: Node = null   # the vehicle you're in
var kills := 0
var headshots := 0

var head: Node3D
var cam: Camera3D
var vm_pivot: Node3D       # gun holder (sway / bob / recoil / ADS)
var gun_root: Node3D
var flash_light: OmniLight3D
var flash_quad: MeshInstance3D
var ray_query := PhysicsRayQueryParameters3D.new()
var audio_gun: AudioStreamPlayer3D
var audio_misc: AudioStreamPlayer
var audio_step: AudioStreamPlayer
var torch: SpotLight3D
var world: Node      # world_builder, for heights / effects parent
var fx_parent: Node3D

class Gun:
	var name: String; var src: String; var mag: int; var ammo: int; var reserve: int
	var rpm: float; var auto: bool; var dmg: float; var pellets: int; var spread: float; var ads_spread: float
	var recoil: float; var reload_t: float; var sound: String; var loud: float; var hold: Vector3; var length: float
	var node: Node3D; var muzzle: Vector3

var guns: Array[Gun] = []
var gi := 0
var cool := 0.0
var reloading := 0.0
var ads := 0.0
var recoil_v := Vector2.ZERO      # camera kick being applied (pitch, yaw)
var kick := 0.0                    # viewmodel push-back
var bob_t := 0.0
var sway := Vector2.ZERO
var step_t := 0.0
var shake := 0.0
var hurt_flash := 0.0
var crouch := 0.0
var spread_now := 0.0
var hitmark := 0.0
var sfx := {}

func _ready() -> void:
	add_to_group("player"); add_to_group("players")
	collision_layer = 2; collision_mask = 1 | 4
	var cs := CollisionShape3D.new(); var cap := CapsuleShape3D.new(); cap.radius = 0.34; cap.height = 1.8
	cs.shape = cap; cs.position.y = 0.9; cs.name = "Shape"; add_child(cs)
	head = Node3D.new(); head.position.y = 1.64; add_child(head)
	cam = Camera3D.new(); cam.fov = 74; cam.near = 0.03; cam.far = 1600; head.add_child(cam); cam.current = true
	cam.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	vm_pivot = Node3D.new(); cam.add_child(vm_pivot)
	gun_root = Node3D.new(); vm_pivot.add_child(gun_root)
	flash_light = OmniLight3D.new(); flash_light.light_color = Color(1, 0.72, 0.38); flash_light.omni_range = 9; flash_light.light_energy = 0; flash_light.shadow_enabled = true
	gun_root.add_child(flash_light)
	flash_quad = MeshInstance3D.new(); var q := QuadMesh.new(); q.size = Vector2(0.22, 0.22); flash_quad.mesh = q
	var fm := StandardMaterial3D.new(); fm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED; fm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA; fm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	fm.albedo_texture = Fx.radial_tex(Color(1, 0.85, 0.5), Color(1, 0.4, 0.1, 0)); fm.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	flash_quad.material_override = fm; flash_quad.visible = false; flash_quad.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	gun_root.add_child(flash_quad)
	torch = SpotLight3D.new(); torch.spot_range = 40; torch.spot_angle = 24; torch.light_energy = 0; torch.shadow_enabled = true
	torch.light_color = Color(1, 0.95, 0.85); torch.position = Vector3(0.2, -0.15, 0); cam.add_child(torch)
	audio_gun = AudioStreamPlayer3D.new(); audio_gun.max_polyphony = 6; audio_gun.unit_size = 30; cam.add_child(audio_gun)
	audio_misc = AudioStreamPlayer.new(); audio_misc.max_polyphony = 6; add_child(audio_misc)
	audio_step = AudioStreamPlayer.new(); audio_step.volume_db = -14; add_child(audio_step)
	for s in ["pistol", "rifle", "shotgun", "click", "reload", "flesh", "ricochet", "hitmark", "step0", "step1", "step2", "step3", "heartbeat"]:
		sfx[s] = load("res://assets/sfx/%s.wav" % s)
	ray_query.collision_mask = 1 | 4 | 8
	ray_query.exclude = [get_rid()]
	_make_guns()
	_equip(0)
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func _make_guns() -> void:
	var defs := [
		["Beretta M9", "wpn_real:R_m9", 15, 60, 380.0, false, 34.0, 1, 1.6, 0.35, 2.2, 1.5, "pistol", 55.0, Vector3(0.17, -0.17, -0.38), 0.22],
		["AKM", "wpn_real:R_akm", 30, 120, 600.0, true, 38.0, 1, 2.6, 0.5, 1.6, 2.3, "rifle", 95.0, Vector3(0.16, -0.2, -0.46), 0.82],
		["Remington 870", "wpn_real:R_r870", 6, 24, 70.0, false, 16.0, 9, 5.5, 4.0, 6.5, 3.2, "shotgun", 110.0, Vector3(0.16, -0.2, -0.5), 0.95],
	]
	for d in defs:
		var g := Gun.new()
		g.name = d[0]; g.src = d[1]; g.mag = d[2]; g.ammo = d[2]; g.reserve = d[3]; g.rpm = d[4]; g.auto = d[5]; g.dmg = d[6]; g.pellets = d[7]
		g.spread = d[8]; g.ads_spread = d[9]; g.recoil = d[10]; g.reload_t = d[11]; g.sound = d[12]; g.loud = d[13]; g.hold = d[14]; g.length = d[15]
		g.node = _gun_mesh(g)
		guns.append(g)

func _gun_mesh(g: Gun) -> Node3D:
	# The real BlendSwap models lie along +-X with Y up. Turn them so the barrel points down -Z (camera forward),
	# scale to real length, and put the grip at the holder origin.
	var holder := Node3D.new(); holder.name = g.name
	var m: Node3D = get_node("/root/Game/World").clone_of(g.src)
	var box: AABB = get_node("/root/Game/World").aabb_of(m)
	var s := g.length / maxf(box.size.x, 0.01)
	m.scale = Vector3.ONE * s
	m.rotation.y = PI / 2        # +X (the muzzle end) becomes -Z, straight down the camera
	m.position = Vector3(0, -box.get_center().y * s, 0)
	holder.add_child(m)
	for mi in m.find_children("*", "MeshInstance3D", true, false) + ([m] if m is MeshInstance3D else []):
		(mi as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		(mi as MeshInstance3D).layers = 2
	g.muzzle = Vector3(0, 0.02, -g.length * 0.5 - 0.02)
	holder.visible = false
	gun_root.add_child(holder)
	return holder

func _equip(i: int) -> void:
	if i < 0 or i >= guns.size() or not owned[i]: return
	for g in guns: g.node.visible = false
	gi = i; guns[gi].node.visible = true; reloading = 0.0; cool = 0.35
	kick = -0.25         # draw: comes up from below
	hud_changed.emit()

func gun() -> Gun: return guns[gi]

func _unhandled_input(e: InputEvent) -> void:
	if dead or down or frozen: return
	if e is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var sens := MOUSE_SENS * lerpf(1.0, 0.6, ads)
		rotate_y(-e.relative.x * sens)
		head.rotation.x = clampf(head.rotation.x - e.relative.y * sens, -1.5, 1.5)
		sway += Vector2(e.relative.x, e.relative.y) * 0.00035
	elif e is InputEventMouseButton and e.pressed and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	elif e is InputEventKey and e.pressed and not e.echo:
		match e.keycode:
			KEY_1: _equip(0)
			KEY_2: _equip(1)
			KEY_3: _equip(2)
			KEY_R: _reload()
			KEY_F: if has_torch: torch.light_energy = 0.0 if torch.light_energy > 0 else 3.5
			KEY_ESCAPE: Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if e is InputEventMouseButton and e.pressed and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		if e.button_index == MOUSE_BUTTON_WHEEL_UP: _cycle(1)
		elif e.button_index == MOUSE_BUTTON_WHEEL_DOWN: _cycle(-1)
		elif e.button_index == MOUSE_BUTTON_LEFT and not gun().auto: _try_fire()

func _cycle(d: int) -> void:
	for k in range(1, guns.size()):
		var j := (gi + d * k + guns.size() * 4) % guns.size()
		if owned[j]: _equip(j); return

func _reload() -> void:
	var g := gun()
	if reloading > 0 or g.ammo >= g.mag or g.reserve <= 0: return
	reloading = g.reload_t
	_play(audio_misc, "reload")

func _physics_process(dt: float) -> void:
	if driving: return
	if down and not dead:
		bleed -= dt
		velocity.x = move_toward(velocity.x, 0, dt * 8); velocity.z = move_toward(velocity.z, 0, dt * 8)
		if not is_on_floor(): velocity.y -= gravity * dt
		move_and_slide()
		head.position.y = lerpf(head.position.y, 0.45, dt * 4); head.rotation.z = lerpf(head.rotation.z, 0.35, dt * 3)
		vm_pivot.visible = false
		if bleed <= 0:
			dead = true; died.emit()
		return
	if dead:
		velocity.x = move_toward(velocity.x, 0, dt * 8); velocity.z = move_toward(velocity.z, 0, dt * 8)
		velocity.y -= gravity * dt; move_and_slide()
		head.position.y = lerpf(head.position.y, 0.35, dt * 3); head.rotation.z = lerpf(head.rotation.z, 0.9, dt * 3)
		return
	if frozen:
		velocity.x = 0; velocity.z = 0
		if not is_on_floor(): velocity.y -= gravity * dt
		move_and_slide(); return
	var input := Input.get_vector("ui_left", "ui_right", "ui_up", "ui_down")
	var k := Vector2(float(Input.is_key_pressed(KEY_D)) - float(Input.is_key_pressed(KEY_A)), float(Input.is_key_pressed(KEY_S)) - float(Input.is_key_pressed(KEY_W)))
	if k != Vector2.ZERO: input = k.normalized()
	var want_sprint := Input.is_key_pressed(KEY_SHIFT) and input.y < 0 and stamina > 0.05 and ads < 0.3
	var crouching := Input.is_key_pressed(KEY_CTRL) or Input.is_key_pressed(KEY_C)
	crouch = move_toward(crouch, 1.0 if crouching else 0.0, dt * 6)
	var hurt := clampf((45.0 - health) / 45.0, 0, 1)
	var speed := (SPRINT if want_sprint else WALK) * lerpf(1.0, 0.55, crouch) * lerpf(1.0, 0.6, ads) * lerpf(1.0, 0.72, hurt) * (1.0 - limp * 0.45)
	limp = maxf(limp - dt / 240.0, 0.0)
	# stealth: how visible and how loud you are right now
	var moving := input != Vector2.ZERO
	vis_mult = lerpf(1.0, 0.42, crouch) * (1.25 if want_sprint and moving else 1.0)
	var g_ = get_node_or_null("/root/Game")
	if g_ and g_.night: vis_mult *= 1.45 if torch.light_energy > 0 else 0.6
	noise_r = 0.0 if not moving else (15.0 if want_sprint else lerpf(5.5, 1.2, crouch))
	stamina = clampf(stamina + (-0.22 if want_sprint and input != Vector2.ZERO else 0.16) * dt, 0, 1)
	var dir := (transform.basis * Vector3(input.x, 0, input.y)).normalized()
	var a := ACCEL if is_on_floor() else AIR_ACCEL
	velocity.x = lerpf(velocity.x, dir.x * speed, clampf(a * dt, 0, 1))
	velocity.z = lerpf(velocity.z, dir.z * speed, clampf(a * dt, 0, 1))
	# no swimming yet: the sea is a wall where the bed drops below 1.2 m of water
	var ahead := global_position + Vector3(velocity.x, 0, velocity.z) * 0.3
	if world and world.height_at(ahead.x, ahead.z) < -1.2:
		velocity.x = 0.0; velocity.z = 0.0
	if not is_on_floor(): velocity.y -= gravity * dt
	elif Input.is_key_pressed(KEY_SPACE) and crouch < 0.5 and stamina > 0.1:
		velocity.y = JUMP; stamina -= 0.1
	var pre := global_position
	move_and_slide()
	_step_up(pre, dir * speed, dt)
	# push Jolt props we walk into
	for i in get_slide_collision_count():
		var c := get_slide_collision(i)
		if c.get_collider() is RigidBody3D:
			(c.get_collider() as RigidBody3D).apply_central_impulse(-c.get_normal() * 1.2 * speed)
	head.position.y = lerpf(1.64, 1.05, crouch)
	_view(dt, input != Vector2.ZERO and is_on_floor(), want_sprint and input != Vector2.ZERO)
	_weapon(dt)

func _step_up(pre: Vector3, want: Vector3, dt: float) -> void:
	## climb kerbs, porch steps and stairs up to 0.45 m without a ramp
	if not is_on_floor() or want.length() < 0.3 or not is_on_wall(): return
	var moved := Vector2(global_position.x - pre.x, global_position.z - pre.z).length()
	if moved > want.length() * dt * 0.6: return
	var fwd := Vector3(want.x, 0, want.z).normalized() * 0.18
	var up := Vector3.UP * 0.45
	if test_move(global_transform, up): return
	if test_move(global_transform.translated(up), fwd): return
	global_position += up + fwd
	apply_floor_snap()

func _view(dt: float, moving: bool, sprinting: bool) -> void:
	var hv := Vector2(velocity.x, velocity.z).length()
	if moving:
		bob_t += dt * hv * 1.9
		step_t += dt * hv
		if step_t > 1.9:
			step_t = 0.0; audio_step.stream = sfx["step%d" % randi_range(0, 3)]; audio_step.pitch_scale = randf_range(0.85, 1.1)
			audio_step.volume_db = -10 if sprinting else -16; audio_step.play()
	var bob := Vector2(sin(bob_t * 0.5) * 0.012, abs(sin(bob_t * 0.5)) * -0.016) * minf(hv / 3.6, 1.6) * lerpf(1.0, 0.2, ads)
	cam.position = Vector3(bob.x, bob.y, 0)
	# recoil recovery: the camera kick decays back toward where you were aiming
	var rec := recoil_v * minf(dt * 14.0, 1.0)
	head.rotation.x = clampf(head.rotation.x + rec.x, -1.5, 1.5); rotate_y(rec.y); recoil_v -= rec
	sway = sway.lerp(Vector2.ZERO, minf(dt * 9.0, 1.0))
	kick = lerpf(kick, 0.0, minf(dt * 12.0, 1.0))
	var hurt := clampf((40.0 - health) / 40.0, 0, 1)
	var t := Time.get_ticks_msec() / 1000.0
	var breathe := Vector2(sin(t * 1.3), sin(t * 2.1)) * (0.003 + 0.012 * hurt) * lerpf(1.0, 0.35, ads)
	ads = move_toward(ads, 1.0 if Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT) and reloading <= 0 and not sprinting else 0.0, dt * 6.5)
	var g := gun()
	var hip := g.hold; var aim := Vector3(0, -0.105 if g.src.ends_with("m9") else -0.12, hip.z + 0.06)
	var pos := hip.lerp(aim, ease(ads, -2.0))
	if sprinting: pos += Vector3(-0.04, -0.06, 0.02)
	pos += Vector3(-sway.x * 0.6 + bob.x * 1.6 + breathe.x, sway.y * 0.6 + bob.y * 1.2 + breathe.y, kick)
	var rl := 0.0
	if reloading > 0:
		var p := 1.0 - reloading / g.reload_t
		rl = sin(p * PI)
		pos += Vector3(0, -0.12 * rl, 0)
	vm_pivot.position = vm_pivot.position.lerp(pos, minf(dt * 22.0, 1.0))
	var toe := lerpf(0.07, 0.0, ads)        # hip: muzzle angled in toward the crosshair, so you see the side of the gun
	vm_pivot.rotation = Vector3(kick * 1.4 + rl * 0.5 + (0.25 if sprinting else 0.0) - 0.03 * (1.0 - ads), toe - sway.x * 0.8 + (0.6 if sprinting else 0.0), -sway.x * 1.2 + rl * 0.7)
	cam.fov = lerpf(cam.fov, lerpf(74.0, 52.0 if g.src.ends_with("akm") else 60.0, ads) + (4.0 if sprinting else 0.0), minf(dt * 10.0, 1.0))
	# camera shake from hits / explosions
	if shake > 0:
		shake = maxf(shake - dt * 2.5, 0)
		cam.rotation = Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)) * shake * 0.025
	else:
		cam.rotation = cam.rotation.lerp(Vector3(0, 0, sway.x * -0.4), minf(dt * 10.0, 1.0))
	hurt_flash = maxf(hurt_flash - dt * 1.6, 0)
	hitmark = maxf(hitmark - dt * 4.0, 0)
	health = minf(100.0, health + dt * (0.6 if health > 30 else 0.0))   # slow natural recovery above 30

func _weapon(dt: float) -> void:
	var g := gun()
	cool -= dt
	if flash_light.light_energy > 0: flash_light.light_energy = maxf(flash_light.light_energy - dt * 90.0, 0); if flash_light.light_energy <= 0: flash_quad.visible = false
	var moving := Vector2(velocity.x, velocity.z).length()
	var target_spread := lerpf(g.spread, g.ads_spread, ads) * (1.0 + moving * 0.18) * (1.6 if not is_on_floor() else 1.0) * lerpf(1.0, 0.7, crouch)
	spread_now = lerpf(spread_now, target_spread, minf(dt * 8, 1))
	if reloading > 0:
		reloading -= dt
		if reloading <= 0:
			var need := g.mag - g.ammo; var take := mini(need, g.reserve); g.ammo += take; g.reserve -= take; hud_changed.emit()
		return
	if g.auto and not frozen and Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED: _try_fire()

func _try_fire() -> void:
	var g := gun()
	if cool > 0 or reloading > 0 or dead or down: return
	if g.ammo <= 0:
		_play(audio_misc, "click"); cool = 0.3
		if g.reserve > 0: _reload()
		return
	g.ammo -= 1; cool = 60.0 / g.rpm
	audio_gun.stream = sfx[g.sound]; audio_gun.pitch_scale = randf_range(0.94, 1.06); audio_gun.play()
	shot_fired.emit(global_position, g.loud)
	flash_light.position = g.muzzle; flash_light.light_energy = 6.0
	flash_quad.position = g.muzzle; flash_quad.visible = true; flash_quad.rotation.z = randf() * TAU
	flash_quad.scale = Vector3.ONE * randf_range(0.8, 1.3) * (1.6 if g.pellets > 1 else 1.0)
	kick = 0.07 + g.recoil * 0.012
	recoil_v += Vector2(deg_to_rad(g.recoil) * lerpf(1.0, 0.6, ads) * randf_range(0.8, 1.1), deg_to_rad(randf_range(-0.5, 0.5) * g.recoil * 0.35))
	var space := get_world_3d().direct_space_state
	var origin := cam.global_position
	var muzzle_w := (gun_root.global_transform * g.node.transform) * g.muzzle
	var ends := []
	for p in g.pellets:
		var sp := deg_to_rad(spread_now)
		var dir := (-cam.global_basis.z).rotated(cam.global_basis.x, randf_range(-sp, sp)).rotated(cam.global_basis.y, randf_range(-sp, sp)).normalized()
		ray_query.from = origin; ray_query.to = origin + dir * 400.0
		var hit := space.intersect_ray(ray_query)
		var end := ray_query.to
		if hit:
			end = hit.position
			_on_hit(hit, dir, g)
		if ends.size() < 4: ends.append([snappedf(end.x, 0.01), snappedf(end.y, 0.01), snappedf(end.z, 0.01), 1 if hit and hit.collider.has_method("take_hit") and not hit.collider.has_method("explode") else 0])
		if p == 0 or randf() < 0.3: Fx.tracer(fx_parent, muzzle_w, end)
	net_shot.emit({"k": "shot", "w": gi, "l": g.loud, "e": ends})
	if g.ammo == 0 and g.reserve > 0: get_tree().create_timer(0.25).timeout.connect(_reload)
	hud_changed.emit()

func _on_hit(hit: Dictionary, dir: Vector3, g: Gun) -> void:
	var col: Object = hit.collider
	var dmg := g.dmg * randf_range(0.9, 1.1)
	if col.has_method("take_hit"):
		var res: Dictionary = col.take_hit(dmg, hit.position, dir, self)
		Fx.blood(fx_parent, hit.position, hit.normal, dir, res.get("head", false))
		hitmark = 1.0
		_play(audio_misc, "hitmark", -10.0)
		# kill credit comes back through Game.zombie_killed (here on the host, or as a "kill" message from it)
	else:
		Fx.impact(fx_parent, hit.position, hit.normal, col is StaticBody3D or col.get_class() == "Terrain3D")
		if randf() < 0.25: Fx.sound_at(fx_parent, sfx["ricochet"], hit.position, -6)
	if col is RigidBody3D:
		(col as RigidBody3D).apply_impulse(dir * g.dmg * 0.35, hit.position - (col as RigidBody3D).global_position)

func hurt(amount: float, from: Vector3) -> void:
	if dead: return
	if down: return
	if driving:     # the dead claw at the car, not at you
		driving.damage(amount * 0.4); return
	health -= amount; hurt_flash = 1.0; shake = maxf(shake, 0.6)
	var away := (global_position - from); away.y = 0
	velocity += away.normalized() * 2.5
	_play(audio_misc, "flesh", -4.0)
	hud_changed.emit()
	if health <= 0:
		health = 0
		if Net.online() and Net.peers.size() > 0:
			# co-op: you go down and bleed out unless someone picks you up (shorter if nobody is close)
			down = true; reloading = 0.0
			var near := false
			for r in get_tree().get_nodes_in_group("remote_players"):
				if not r.down and not r.dead and r.global_position.distance_to(global_position) < 150: near = true
			bleed = BLEED if near else 20.0
			hud_changed.emit()
		else:
			dead = true; died.emit()

func revived() -> void:
	if not down or dead: return
	down = false; health = 40.0; head.rotation.z = 0; vm_pivot.visible = true; hurt_flash = 0.5
	hud_changed.emit()

func respawn(at: Vector3) -> void:
	down = false; dead = false; health = 100.0; stamina = 1.0; global_position = at; velocity = Vector3.ZERO
	head.position.y = 1.64; head.rotation = Vector3.ZERO; vm_pivot.visible = true
	for g in guns: g.ammo = g.mag; g.reserve = maxi(g.reserve, g.mag * 2)
	hud_changed.emit()

func add_ammo(n_mags: int) -> void:
	for g in guns: g.reserve += g.mag * n_mags
	hud_changed.emit()

func _play(p: Node, s: String, db := 0.0) -> void:
	if p is AudioStreamPlayer:
		(p as AudioStreamPlayer).stream = sfx[s]; (p as AudioStreamPlayer).volume_db = db; (p as AudioStreamPlayer).play()
