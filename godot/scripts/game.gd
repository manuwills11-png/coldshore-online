extends Node3D
## Root of the phase-1 slice: lighting and atmosphere, builds the world, spawns the survivor and the dead of Greywater,
## routes noise to zombies, wakes sleepers as you approach, runs the HUD and the death / restart loop.

const ZOMBIE := preload("res://scripts/zombie.gd")
const PLAYER := preload("res://scripts/player.gd")

var world: Node3D
var player: CharacterBody3D
var fx: Node3D
var hud: Control
var env: Environment
var sun: DirectionalLight3D
var zombies: Array = []
var total_z := 0
var wake_i := 0
var quality := 2
var loading: Label
var wind: AudioStreamPlayer
var started := false
var auto_test := ""

func _ready() -> void:
	name = "Game"
	var args := OS.get_cmdline_user_args()
	for a in args:
		if a.begins_with("--shot="): auto_test = a.substr(7)
	_environment()
	fx = Node3D.new(); fx.name = "FX"; add_child(fx)
	world = Node3D.new(); world.name = "World"; world.set_script(load("res://scripts/world_builder.gd")); add_child(world)
	var cl := CanvasLayer.new(); add_child(cl)
	loading = Label.new(); loading.text = "COLDSHORE\nbuilding Calder County…"; loading.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	loading.set_anchors_preset(Control.PRESET_CENTER); loading.add_theme_font_size_override("font_size", 30); cl.add_child(loading)
	await get_tree().process_frame
	await world.build()
	_spawn()
	loading.queue_free()
	started = true
	if auto_test != "": _run_auto_test()

func _environment() -> void:
	env = Environment.new()
	var sky := Sky.new(); var pano := PanoramaSkyMaterial.new(); pano.panorama = load("res://assets/sky/overcast.hdr"); pano.energy_multiplier = 0.85
	sky.sky_material = pano; env.background_mode = Environment.BG_SKY; env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY; env.ambient_light_sky_contribution = 1.0; env.ambient_light_energy = 0.8
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_AGX; env.tonemap_exposure = 1.0; env.tonemap_white = 6.0
	env.ssao_enabled = true; env.ssao_radius = 1.4; env.ssao_intensity = 2.2; env.ssao_power = 1.6
	env.ssil_enabled = true; env.ssil_radius = 4.0
	env.ssr_enabled = false
	env.sdfgi_enabled = true; env.sdfgi_use_occlusion = true; env.sdfgi_cascades = 4; env.sdfgi_min_cell_size = 0.25; env.sdfgi_energy = 0.8
	env.glow_enabled = true; env.glow_intensity = 0.5; env.glow_bloom = 0.04; env.glow_hdr_threshold = 1.2
	env.fog_enabled = true; env.fog_mode = Environment.FOG_MODE_DEPTH; env.fog_light_color = Color(0.56, 0.6, 0.63); env.fog_density = 0.4
	env.fog_depth_begin = 60.0; env.fog_depth_end = 900.0; env.fog_aerial_perspective = 0.6; env.fog_sky_affect = 0.25
	env.volumetric_fog_enabled = true; env.volumetric_fog_density = 0.012; env.volumetric_fog_albedo = Color(0.72, 0.74, 0.76)
	env.volumetric_fog_length = 96.0; env.volumetric_fog_anisotropy = 0.45; env.volumetric_fog_ambient_inject = 0.4; env.volumetric_fog_sky_affect = 0.0
	env.adjustment_enabled = true; env.adjustment_saturation = 0.82; env.adjustment_contrast = 1.08
	var we := WorldEnvironment.new(); we.environment = env
	var cam_attr := CameraAttributesPractical.new(); cam_attr.dof_blur_far_enabled = false; we.camera_attributes = cam_attr
	add_child(we)
	sun = DirectionalLight3D.new(); sun.rotation_degrees = Vector3(-38, -35, 0); sun.light_energy = 1.25; sun.light_color = Color(1.0, 0.92, 0.82)
	sun.shadow_enabled = true; sun.directional_shadow_max_distance = 160; sun.light_angular_distance = 1.6
	sun.directional_shadow_blend_splits = true; sun.shadow_bias = 0.04; sun.shadow_normal_bias = 1.2; sun.light_volumetric_fog_energy = 1.4
	add_child(sun)
	wind = AudioStreamPlayer.new(); wind.stream = load("res://assets/sfx/wind.wav"); wind.volume_db = -16; add_child(wind)
	(wind.stream as AudioStreamWAV).loop_mode = AudioStreamWAV.LOOP_FORWARD
	(wind.stream as AudioStreamWAV).loop_end = (wind.stream as AudioStreamWAV).data.size() / 2
	wind.play()

func set_quality(q: int) -> void:
	# 0 low, 1 medium, 2 high. High is the Forward+ showcase: SDFGI, volumetric fog, SSIL.
	quality = q
	env.sdfgi_enabled = q >= 2; env.ssil_enabled = q >= 2; env.volumetric_fog_enabled = q >= 1; env.ssao_enabled = q >= 1
	sun.directional_shadow_max_distance = [70.0, 120.0, 160.0][q]
	get_viewport().scaling_3d_scale = [0.67, 0.85, 1.0][q]

func _spawn() -> void:
	var L: Dictionary = world.layout
	player = CharacterBody3D.new(); player.name = "Player"; player.set_script(PLAYER)
	player.world = world; player.fx_parent = fx
	var p: Array = L.player
	player.position = Vector3(p[0], world.height_at(p[0], p[2]) + 0.2, p[2]); player.rotation.y = p[3] + PI
	add_child(player)
	if world.terrain and world.terrain.has_method("set_camera"): world.terrain.set_camera(player.cam)
	player.shot_fired.connect(func(pos, loud): noise(pos, loud))
	player.died.connect(_on_died)
	var rng := RandomNumberGenerator.new(); rng.seed = 404
	for z in L.zombies:
		var zb := CharacterBody3D.new(); zb.set_script(ZOMBIE)
		zb.setup(z[3], Vector3(z[0], world.height_at(z[0], z[2]) + 0.05, z[2]), player, rng.randf() < 0.22)
		zb.rotation.y = rng.randf() * TAU
		add_child(zb); zombies.append(zb)
	total_z = zombies.size()
	hud = Control.new(); hud.set_script(load("res://scripts/hud.gd")); hud.game = self
	var cl := CanvasLayer.new(); cl.add_child(hud); add_child(cl)
	player.hud_changed.connect(hud.refresh); hud.refresh()

func noise(pos: Vector3, loud: float) -> void:
	for z in zombies:
		if is_instance_valid(z) and z.global_position.distance_to(pos) < loud: z.hear(pos, loud)

func _process(dt: float) -> void:
	if not started: return
	# Wake a slice of sleeping zombies each frame when you get near them.
	var n := zombies.size()
	if n == 0: return
	for k in 12:
		wake_i = (wake_i + 1) % n
		var z = zombies[wake_i]
		if not is_instance_valid(z):
			zombies.remove_at(wake_i); n -= 1
			if n == 0: return
			wake_i = wake_i % n; continue
		if z.asleep and z.global_position.distance_to(player.global_position) < 120.0: z._wake()
	# pick up ammo crates by walking up and pressing E
	if Input.is_key_pressed(KEY_E):
		for c in get_tree().get_nodes_in_group("loot"):
			if c.global_position.distance_to(player.global_position) < 2.2:
				player.add_ammo(2); hud.toast("Ammo crate: +2 magazines for every gun"); c.remove_from_group("loot"); c.queue_free(); break
	if Input.is_key_pressed(KEY_F1): set_quality(0)
	elif Input.is_key_pressed(KEY_F2): set_quality(1)
	elif Input.is_key_pressed(KEY_F3): set_quality(2)

func kills_left() -> int:
	var alive := 0
	for z in zombies:
		if is_instance_valid(z) and z.state != z.S.DEAD: alive += 1
	return alive

func _on_died() -> void:
	hud.show_death()

func _unhandled_input(e: InputEvent) -> void:
	if e is InputEventKey and e.pressed and e.keycode == KEY_ENTER and player and player.dead:
		get_tree().reload_current_scene()

## ---------- automated capture for screenshots and checks (run with: -- --shot=NAME)
func _run_auto_test() -> void:
	await get_tree().create_timer(1.0).timeout
	var shots := {
		"town": [Vector3(-60, 0, 6), -PI / 2 - 0.25, -0.05],
		"checkpoint": [Vector3(-222, 0, 10), PI / 2 + 0.3, -0.04],
		"street": [Vector3(4, 0, 40), PI, -0.02],
		"vic": [Vector3(52, 0, -4), 0.65, 0.02],
		"coast": [Vector3(196, 0, 30), -PI / 2 - 0.3, -0.04],
		"hills": [Vector3(-200, 0, -170), 0.6, 0.0],
	}
	var names: Array = shots.keys() if auto_test == "all" else [auto_test]
	var out := {}
	for nm in names:
		var s: Array = shots[nm]
		var pos: Vector3 = s[0]; pos.y = world.height_at(pos.x, pos.z) + 0.05
		player.global_position = pos; player.rotation.y = s[1]; player.head.rotation.x = s[2]
		player.velocity = Vector3.ZERO
		if nm == "town" or nm == "street":
			# pull a few zombies into view
			var k := 0
			for z in zombies:
				if k >= 5: break
				var fwd: Vector3 = -player.global_basis.z
				var zp: Vector3 = pos + fwd * (9.0 + k * 3.0) + player.global_basis.x * (k - 2) * 2.2
				zp.y = world.height_at(zp.x, zp.z)
				z.global_position = zp; z._wake(); z.set_state(z.S.CHASE); z.agent.target_position = pos; k += 1
		for f in 90: await get_tree().physics_frame
		await RenderingServer.frame_post_draw
		var img := get_viewport().get_texture().get_image()
		img.save_jpg("user://shot_%s.jpg" % nm, 0.88)
		out[nm] = {"fps": Engine.get_frames_per_second(), "pos": str(player.global_position)}
		print("SHOT ", nm, " ", out[nm])
	# gameplay check: shoot an explosive barrel and a zombie
	var barrels := get_tree().get_nodes_in_group("props").filter(func(b): return b.has_method("explode"))
	print("CHECK barrels=", barrels.size(), " zombies=", zombies.size(), " nav_polys=", world.nav_region.navigation_mesh.get_polygon_count())
	if barrels.size():
		var b: RigidBody3D = barrels[0]; var zc := 0
		for z in zombies:
			if zc < 3:
				z.global_position = b.global_position + Vector3(2 + zc, 0.2, 1); z._wake(); zc += 1
		player.global_position = b.global_position + Vector3(0, 0, 14); player.health = 100
		for f in 3: await get_tree().physics_frame
		b.explode()
		for f in 30: await get_tree().physics_frame
		var dead := 0
		for z in zombies:
			if is_instance_valid(z) and z.state == z.S.DEAD: dead += 1
		print("CHECK after barrel: dead zombies=", dead, " player hp=", player.health)
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_jpg("user://shot_blast.jpg", 0.88)
	# zombie pathing: one zombie should find a path to the player
	var z0 = null
	for z in zombies:
		if is_instance_valid(z) and z.state != z.S.DEAD: z0 = z; break
	if z0:
		player.global_position = Vector3(10, world.height_at(10, 10) + 0.1, 10)
		z0.global_position = Vector3(-30, world.height_at(-30, 30) + 0.1, 30); z0._wake(); z0.last_seen = player.global_position; z0.set_state(z0.S.CHASE)
		z0.agent.target_position = player.global_position
		var d0: float = z0.global_position.distance_to(player.global_position)
		for f in 240: await get_tree().physics_frame
		print("CHECK zombie chase: start=", snappedf(d0, 0.1), " after 4s=", snappedf(z0.global_position.distance_to(player.global_position), 0.1), " path_pts=", z0.agent.get_current_navigation_path().size())
	get_tree().quit()
