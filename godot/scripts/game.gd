extends Node3D
## Root of the phase-1 slice: lighting and atmosphere, builds the world, spawns the survivor and the dead of Greywater,
## routes noise to zombies, wakes sleepers as you approach, runs the HUD and the death / restart loop.

const ZOMBIE := preload("res://scripts/zombie.gd")
const PLAYER := preload("res://scripts/player.gd")
const REMOTE := preload("res://scripts/remote_player.gd")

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
var net_test := ""            # automated co-op checks: --net=host | --net=join
var remotes := {}             # peer id -> remote player node
var barrels := {}             # layout index -> explosive barrel
var loot := {}                # layout index -> ammo crate
var st_t := 0.0
var zs_t := 0.0
var revive_hold := 0.0
var spawn_at := Vector3.ZERO
var menu: Control
# ---- story mode
var story := false
var story_continue := false
var background := "mechanic"
var director: Node
var chapter: Node
var npcs := {}                # "ELI" -> story character
var combat := false           # any of the dead actively hunting near you
var night := false
var sight_mult := 1.0
var tick_hooks: Array = []    # callables run every frame (scripted motion)
var interacts: Array = []     # {pos, text, cb, once}
var talk_lines := {}          # who -> [line ids] for optional conversations (E on them)
var talk_i := {}
var rain: GPUParticles3D
var rain_snd: AudioStreamPlayer
var dark_inside := false
var e_was := false
# ---- driving
const VEHICLE := preload("res://scripts/vehicle.gd")
var driving: Node = null
var hotwire_t := 0.0
var drive_e_was := false

func _ready() -> void:
	name = "Game"
	var args := OS.get_cmdline_user_args()
	var mode := ""; var code := ""
	for a in args:
		if a.begins_with("--shot="): auto_test = a.substr(7); mode = "solo"
		elif a.begins_with("--net="): net_test = a.substr(6)
		elif a.begins_with("--url="): Net.url = a.substr(6)
		elif a.begins_with("--name="): Net.my_name = a.substr(7)
	_environment()
	var mcl := CanvasLayer.new(); add_child(mcl)
	if "--story" in args: mode = "story"
	if "--solo" in args: mode = "solo"
	if "--story-continue" in args or Net.get_meta("boot", "") == "continue": mode = "story"; story_continue = true; Net.set_meta("boot", "")
	if net_test.begins_with("host"): mode = "host"
	elif net_test.begins_with("join"):
		mode = "join"
		while not FileAccess.file_exists("user://nettest_code.txt"): await get_tree().create_timer(0.5).timeout
		code = FileAccess.get_file_as_string("user://nettest_code.txt").strip_edges()
	if mode == "":
		menu = Control.new(); menu.set_script(load("res://scripts/menu.gd")); mcl.add_child(menu)
		if "--menushot" in args:
			await get_tree().create_timer(1.5).timeout; await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_jpg("user://shot_menu.jpg", 0.9); get_tree().quit(); return
		var choice: Array = await menu.chosen
		mode = choice[0]; code = choice[1]
	if mode.begins_with("story"):
		story = true
		if mode == "story-continue": story_continue = true
		if menu: background = menu.background()
		mode = "solo"
	while mode != "solo":
		Net.start("create" if mode == "host" else "join:" + code)
		var ok := await _wait_room()
		if ok: break
		if menu == null: push_error("co-op connect failed"); get_tree().quit(1); return
		var choice: Array = await menu.chosen
		mode = choice[0]; code = choice[1]
	if menu: menu.queue_free()
	if net_test.begins_with("host"): FileAccess.open("user://nettest_code.txt", FileAccess.WRITE).store_string(Net.code)
	fx = Node3D.new(); fx.name = "FX"; add_child(fx)
	world = Node3D.new(); world.name = "World"; world.set_script(load("res://scripts/world_builder.gd")); add_child(world)
	var cl := CanvasLayer.new(); add_child(cl)
	loading = Label.new(); loading.text = "COLDSHORE\nbuilding Calder County…"; loading.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	loading.set_anchors_preset(Control.PRESET_CENTER); loading.add_theme_font_size_override("font_size", 30); cl.add_child(loading)
	await get_tree().process_frame
	await world.build()
	_spawn()
	_net_setup()
	loading.queue_free()
	started = true
	if story: _start_story()
	if "--storytest" in OS.get_cmdline_user_args(): _run_story_test()
	if "--drivetest" in OS.get_cmdline_user_args(): _run_drive_test()
	if auto_test != "": _run_auto_test()
	if net_test != "": _run_net_test()

func _wait_room() -> bool:
	var res := [0]
	var a := func(_c): res[0] = 1
	var b := func(_w): res[0] = -1
	Net.room_joined.connect(a); Net.room_failed.connect(b)
	while res[0] == 0: await get_tree().process_frame
	Net.room_joined.disconnect(a); Net.room_failed.disconnect(b)
	return res[0] == 1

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
	spawn_at = Vector3(p[0], world.height_at(p[0], p[2]) + 0.2, p[2])
	if Net.online():   # spread the squad out along the road a little
		spawn_at += Vector3(0, 0, (Net.my_id % 6 - 2.5) * 1.6)
	player.position = spawn_at; player.rotation.y = p[3] + PI
	add_child(player)
	if world.terrain and world.terrain.has_method("set_camera"): world.terrain.set_camera(player.cam)
	player.shot_fired.connect(func(pos, loud): noise(pos, loud))
	player.died.connect(_on_died)
	var rng := RandomNumberGenerator.new(); rng.seed = 404       # same seed on every machine: same zombies, same runners
	var zi := 0
	for z in ([] if story else L.zombies):
		var zb := CharacterBody3D.new(); zb.set_script(ZOMBIE)
		zb.setup(z[3], Vector3(z[0], world.height_at(z[0], z[2]) + 0.05, z[2]), player, rng.randf() < 0.22, zi)
		zb.rotation.y = rng.randf() * TAU
		zb.puppet = not Net.is_host()
		add_child(zb); zombies.append(zb); zi += 1
	for b in get_tree().get_nodes_in_group("props"):
		if b.has_meta("iid"):
			if b.has_method("explode"): barrels[int(b.get_meta("iid"))] = b
			if b.is_in_group("loot"): loot[int(b.get_meta("iid"))] = b
	total_z = zombies.size()
	hud = Control.new(); hud.set_script(load("res://scripts/hud.gd")); hud.game = self
	var cl := CanvasLayer.new(); cl.add_child(hud); add_child(cl)
	player.hud_changed.connect(hud.refresh); hud.refresh()

## ---------- driving: any car in the county can be hotwired; a hotwired car stays drivable
func _nearest_car(r: float) -> Node3D:
	var best: Node3D = null; var bd := r
	for c in get_tree().get_nodes_in_group("vehicles") + get_tree().get_nodes_in_group("cars"):
		if not is_instance_valid(c): continue
		var d: float = c.global_position.distance_to(player.global_position)
		if d < bd: bd = d; best = c
	return best

func make_vehicle(static_car: Node3D) -> Node:
	## swap a parked (static) car for a drivable one, keeping its model, paint and place
	var mdl: Node3D = null
	for ch in static_car.get_children():
		if ch is Node3D and not (ch is CollisionShape3D) and not (ch is OmniLight3D): mdl = ch; break
	var xf := static_car.global_transform
	var kind := String(mdl.name).to_lower() if mdl else ""
	var v := RigidBody3D.new(); v.set_script(VEHICLE)
	if mdl: static_car.remove_child(mdl); mdl.transform = Transform3D.IDENTITY
	v.setup(mdl if mdl else world.clone_of("car:Car"), kind)
	static_car.queue_free()
	add_child(v); v.global_transform = Transform3D(Basis(Vector3.UP, xf.basis.get_euler().y), xf.origin + Vector3.UP * 0.4)
	return v

func enter_vehicle(v: Node) -> void:
	driving = v; player.driving = v; v.driver = player; v.engine_on = true
	player.visible = false; player.collision_layer = 0; player.collision_mask = 0; player.frozen = true
	v.cam_yaw = v.rotation.y; v.cam.global_position = v.global_position + Vector3.UP * 3; v.cam.current = true
	v.set_lights(night)
	var seat := 1
	for n in npcs.values():
		if n.mode == "follow" and not n.down and n.global_position.distance_to(v.global_position) < 30.0 and seat < v.seats.size():
			n.riding = v; v.riders[seat] = n; n.collision_layer = 0; n.collision_mask = 0; seat += 1
	hud.toast("W/S drive · A/D steer · Space handbrake · C camera · E get out")

func exit_vehicle() -> void:
	var v := driving
	if v == null: return
	if v.linear_velocity.length() > 4.0: hud.toast("Slow down to get out"); return
	v.engine_on = false; v.driver = null; v.throttle = 0; v.brake = 0.4; v.set_lights(false)
	var side: Vector3 = v.global_basis.x * (v.box.size.x * 0.5 + 0.9)
	var out: Vector3 = v.global_position - side
	out.y = world.height_at(out.x, out.z) + 0.1
	player.global_position = out; player.rotation.y = v.rotation.y
	player.visible = true; player.collision_layer = 2; player.collision_mask = 1 | 4; player.frozen = false; player.driving = null; player.velocity = Vector3.ZERO
	player.cam.current = true
	var k := 0
	for i in v.riders.size():
		var n = v.riders[i]
		if n and is_instance_valid(n):
			n.riding = null; n.collision_layer = 2; n.collision_mask = 1; v.riders[i] = null
			var p: Vector3 = v.global_position + side * (1.0 if k % 2 == 0 else -1.0) * 1.2 + v.global_basis.z * (k * 1.2)
			p.y = world.height_at(p.x, p.z) + 0.1; n.global_position = p; k += 1
	driving = null

func _drive_tick(dt: float) -> void:
	var e_now := Input.is_key_pressed(KEY_E)
	if driving:
		driving.drive_input(dt)
		player.global_position = driving.global_position + Vector3.UP * 0.6
		if e_now and not drive_e_was: exit_vehicle()
		var c_now := Input.is_key_pressed(KEY_C)
		if c_now and not c_was: driving.cam_mode = 1 - driving.cam_mode
		c_was = c_now
		hud.prompt = "%d km/h%s" % [int(driving.linear_velocity.length() * 3.6), "   ·   car %d%%" % int(driving.hp) if driving.hp < 100 else ""]
		drive_e_was = e_now
		return
	drive_e_was = e_now
	if player.frozen or player.dead or player.down: hotwire_t = 0.0; return
	var c := _nearest_car(3.4)
	if c == null or (director and director.in_cut): hotwire_t = 0.0; return
	if c.is_in_group("vehicles"):
		if c.hp <= 0: hud.prompt = "This one's wrecked"; return
		hud.prompt = "E   Drive"
		if e_now and not e_was_car: enter_vehicle(c)
	else:
		var need := 2.0 if background == "mechanic" else 3.5
		if npcs.has("ELI") and npcs.ELI.mode == "follow" and npcs.ELI.global_position.distance_to(c.global_position) < 8: need *= 0.7
		hud.prompt = "Hold E   Hotwire" + (" (%d%%)" % int(hotwire_t / need * 100) if hotwire_t > 0 else "")
		if e_now:
			hotwire_t += dt
			if hotwire_t >= need:
				hotwire_t = 0.0
				var v = make_vehicle(c)
				enter_vehicle(v)
		else: hotwire_t = 0.0
	e_was_car = e_now

var e_was_car := false
var c_was := false

## ---------- story mode
func _start_story() -> void:
	if OS.get_environment("CS_SHOTSTEP") != "":
		# screenshot runs: start at a given beat (with the party it would have by then)
		var st := OS.get_environment("CS_SHOTSTEP")
		var party := {"drive": [], "wreck": [], "hollow": [], "eli": [], "dawn": ["ELI"], "bravo": ["ELI"], "hold": ["ELI"], "clinic": ["ELI", "REY"], "goodbye": ["ELI", "REY"], "dusk": ["ELI", "REY", "JUN", "MIA"], "gate": ["ELI", "REY", "JUN", "MIA"], "union": ["ELI", "REY", "JUN", "MIA"], "fuel": ["ELI", "REY"], "fire": [], "siege": ["ELI", "REY", "JUN"], "morning": ["ELI", "REY", "JUN"]}
		FileAccess.open("user://story_day6.json", FileAccess.WRITE).store_string(JSON.stringify({"step": st, "flags": {}, "bg": "mechanic", "look": "PM1", "party": party.get(st, []),
			"player": {"hp": 100, "owned": [true, false, st in ["clinic", "goodbye", "dusk", "gate", "union", "fuel", "fire", "siege", "morning"]], "ammo": [[12, 16], [0, 0], [6, 12]], "torch": true}}))
		story_continue = true
	director = Node.new(); director.name = "Director"; director.set_script(load("res://scripts/story/director.gd")); director.game = self; add_child(director)
	director.look = Net.my_look
	chapter = Node.new(); chapter.name = "Day6"; chapter.set_script(load("res://scripts/story/part2.gd")); add_child(chapter)
	hud.objective_mode = true
	chapter.start(story_continue)

func spawn_zombie(kind: String, pos: Vector3, run := false) -> Node:
	var zb := CharacterBody3D.new(); zb.set_script(ZOMBIE)
	zb.setup(kind, pos + Vector3.UP * 0.05, player, run, zombies.size())
	add_child(zb); zombies.append(zb); total_z += 1
	return zb

func alive_near(p: Vector3, r: float, hunting_only := true) -> int:
	var n := 0
	for z in zombies:
		if is_instance_valid(z) and z.state != z.S.DEAD and z.global_position.distance_to(p) < r:
			if not hunting_only or z.state in [z.S.CHASE, z.S.ATTACK, z.S.ALERT, z.S.STAGGER]: n += 1
	return n

func add_interact(pos: Vector3, text: String, cb: Callable, once := true) -> void:
	interacts.append({"pos": pos, "text": text, "cb": cb, "once": once})

func add_pickup(pos: Vector3, text: String, cb: Callable) -> void:
	# a small glowing item on the ground or a car roof
	var mi := MeshInstance3D.new(); var bm := BoxMesh.new(); bm.size = Vector3(0.22, 0.12, 0.16); mi.mesh = bm
	var m := StandardMaterial3D.new(); m.albedo_color = Color(0.6, 0.5, 0.3); m.emission_enabled = true; m.emission = Color(1, 0.8, 0.4); m.emission_energy_multiplier = 0.6
	mi.material_override = m; add_child(mi); mi.global_position = pos
	var it := {"pos": pos, "text": text, "once": true, "node": mi}
	it.cb = func(): cb.call(); mi.queue_free()
	interacts.append(it)

func set_time(hour: float) -> void:
	## sun or moon, sky brightness, fog colour, and whether the dead see further (day) or less far (night)
	night = hour < 5.6 or hour > 19.6
	var day_k := clampf(sin((hour - 6.0) / 12.0 * PI), 0.0, 1.0)
	var low := 1.0 - day_k
	sun.rotation_degrees = Vector3(-lerpf(8.0, 52.0, day_k), -35.0 + (hour - 12.0) * 6.0, 0)
	if night:
		# moonlit and readable, the way good night levels are: cold blue key light, shapes visible, detail lost
		sun.light_color = Color(0.6, 0.7, 1.0); sun.light_energy = 0.32; sun.rotation_degrees = Vector3(-42, 25, 0)
		env.sky.sky_material.energy_multiplier = 0.14; env.ambient_light_energy = 0.4; env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		env.ambient_light_color = Color(0.32, 0.38, 0.55)
		env.fog_light_color = Color(0.09, 0.11, 0.15); env.volumetric_fog_density = 0.018; env.volumetric_fog_albedo = Color(0.35, 0.38, 0.45)
		env.tonemap_exposure = 1.5
	else:
		env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
		var warm := clampf(low * 1.4, 0, 1)
		sun.light_color = Color(1.0, 0.92, 0.82).lerp(Color(1.0, 0.62, 0.38), warm); sun.light_energy = lerpf(0.45, 1.25, day_k)
		env.sky.sky_material.energy_multiplier = lerpf(0.25, 0.85, day_k); env.ambient_light_energy = lerpf(0.35, 0.8, day_k)
		env.fog_light_color = Color(0.56, 0.6, 0.63).lerp(Color(0.62, 0.48, 0.4), warm); env.volumetric_fog_density = lerpf(0.02, 0.012, day_k)
		env.volumetric_fog_albedo = Color(0.72, 0.74, 0.76); env.tonemap_exposure = 1.0
	sight_mult = 0.6 if night else 1.0
	for l in get_tree().get_nodes_in_group("street_lights"): l.visible = night or hour > 18.0

func set_rain(on: bool) -> void:
	if on and rain == null:
		rain = GPUParticles3D.new(); rain.amount = 6000; rain.lifetime = 1.1; rain.visibility_aabb = AABB(Vector3(-30, -30, -30), Vector3(60, 60, 60))
		var pm := ParticleProcessMaterial.new(); pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX; pm.emission_box_extents = Vector3(22, 0.5, 22)
		pm.direction = Vector3(0.12, -1, 0.05); pm.spread = 2.0; pm.initial_velocity_min = 16; pm.initial_velocity_max = 20; pm.gravity = Vector3(0, -9.8, 0)
		rain.process_material = pm
		var q := QuadMesh.new(); q.size = Vector2(0.012, 0.5)
		var m := StandardMaterial3D.new(); m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED; m.albedo_color = Color(0.75, 0.8, 0.88, 0.32)
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA; m.billboard_mode = BaseMaterial3D.BILLBOARD_FIXED_Y; q.material = m; rain.draw_pass_1 = q
		rain.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(rain)
		rain_snd = AudioStreamPlayer.new(); rain_snd.stream = load("res://assets/sfx/rain.wav"); rain_snd.volume_db = -9; add_child(rain_snd)
		(rain_snd.stream as AudioStreamWAV).loop_mode = AudioStreamWAV.LOOP_FORWARD; (rain_snd.stream as AudioStreamWAV).loop_end = (rain_snd.stream as AudioStreamWAV).data.size() / 2
		rain_snd.play()
	if rain: rain.emitting = on and not dark_inside; rain_snd.playing = on
	env.ssr_enabled = on        # wet streets reflect

func indoor_dark(on: bool) -> void:
	## inside the clinic: the sky light is shut out so only torches and lamps light the rooms
	dark_inside = on
	env.ambient_light_energy = 0.1 if on else (0.4 if night else 0.6)
	sun.light_energy = 0.15 if on else sun.light_energy
	if rain: rain.emitting = not on and rain_snd.playing
	if on and player.has_torch: player.torch.light_energy = 3.5

## the Hartwell house stands in for Greywater Clinic; spots measured by tools/scan_vic (ground floor ~8.6-8.9 m, upstairs 11.2 m,
## porch on the south side at x 36-38, stairs at x 37.5 climbing from z -33 to z -37)
const CLINIC_SPOTS := [[27.5, 8.7, -30.0], [31.0, 8.7, -29.5], [40.5, 8.7, -42.0], [42.0, 8.7, -43.0], [41.5, 9.0, -35.0], [40.0, 9.0, -33.0], [40.5, 11.35, -38.5], [42.0, 11.35, -42.0]]
const CLINIC_UP := [29.5, 11.3, -32.0]       # the bay-window bedroom (tools/look_vic renders it)
const CLINIC_ROOM := {"player": [30.3, 11.3, -31.0], "june": [29.6, 11.3, -33.5], "tom": [27.7, 11.3, -32.1], "mia": [28.5, 11.3, -33.2]}
func clinic_spots() -> Array:
	return CLINIC_SPOTS.map(func(p): return Vector3(p[0], p[1], p[2]))
func clinic_upstairs() -> Vector3:
	return Vector3(CLINIC_UP[0], CLINIC_UP[1], CLINIC_UP[2])
func clinic_room() -> Dictionary:
	return {"player": _v(CLINIC_ROOM.player), "june": _v(CLINIC_ROOM.june), "tom": _v(CLINIC_ROOM.tom), "mia": _v(CLINIC_ROOM.mia)}
func _v(a: Array) -> Vector3: return Vector3(a[0], a[1], a[2])

func _story_tick(dt: float) -> void:
	for h in tick_hooks.duplicate(): h.call(dt)
	# a fight is on when any of the dead nearby are hunting someone
	var c := false
	for z in zombies:
		if is_instance_valid(z) and z.state in [z.S.CHASE, z.S.ATTACK] and z.global_position.distance_to(player.global_position) < 50.0: c = true; break
	combat = c
	if rain: rain.global_position = player.global_position + Vector3.UP * 12.0
	# E: interactables, then companions to talk to
	var e_now := Input.is_key_pressed(KEY_E)
	var prompt := ""
	var best = null; var bd := 2.4
	for it in interacts:
		var d: float = player.global_position.distance_to(it.pos)
		if d < bd: bd = d; best = it
	if best:
		prompt = "E   " + best.text
		if e_now and not e_was and not player.frozen:
			if best.once: interacts.erase(best)
			best.cb.call()
	elif not combat:
		for who in talk_lines:
			if npcs.has(who) and npcs[who].global_position.distance_to(player.global_position) < 2.6 and talk_lines[who].size() > 0:
				prompt = "E   Talk to %s" % director.NAMES.get(who, who)
				if e_now and not e_was and not player.frozen:
					var i: int = talk_i.get(who, 0)
					if i < talk_lines[who].size():
						director.bark(talk_lines[who][i]); talk_i[who] = i + 1
						if i + 1 >= talk_lines[who].size(): talk_lines[who] = []
				break
	for n in npcs.values():
		if n.down and n.global_position.distance_to(player.global_position) < 2.4: prompt = "Hold E   Help %s up" % director.NAMES.get(n.who, n.who)
	hud.prompt = prompt
	e_was = e_now

func noise(pos: Vector3, loud: float) -> void:
	for z in zombies:
		if is_instance_valid(z) and z.global_position.distance_to(pos) < loud: z.hear(pos, loud)

func _process(dt: float) -> void:
	if not started: return
	_net_tick(dt)
	if story and director: _story_tick(dt)
	elif hud: hud.prompt = ""
	_drive_tick(dt)
	# Wake a slice of sleeping zombies each frame when any player gets near them (the host does this for everyone).
	var n := zombies.size()
	if n == 0 or not Net.is_host(): pass
	else:
		var players := get_tree().get_nodes_in_group("players")
		for k in 12:
			wake_i = (wake_i + 1) % n
			var z = zombies[wake_i]
			if not is_instance_valid(z) or not z.asleep: continue
			for pl in players:
				if z.global_position.distance_to(pl.global_position) < 120.0: z._wake(); break
	# revive a downed teammate (hold E beside them), otherwise E picks up ammo crates
	revive_hold = 0.0 if not Input.is_key_pressed(KEY_E) else revive_hold
	if Input.is_key_pressed(KEY_E) and not player.down and not player.dead:
		var r := _downed_near()
		if r:
			revive_hold += dt
			if revive_hold >= 2.0:
				revive_hold = 0.0
				if r.is_in_group("npcs"): r.revived()
				else:
					Net.send_to(r.id, {"k": "revive", "by": Net.my_name}); r.down = false
					hud.toast("You picked up %s." % r.pname)
		else:
			for i in loot:
				var c = loot[i]
				if is_instance_valid(c) and c.global_position.distance_to(player.global_position) < 2.2:
					_take_loot(i); Net.send_all({"k": "loot", "i": i}); player.add_ammo(2); hud.toast("Ammo crate: +2 magazines for every gun"); break
	if Input.is_key_pressed(KEY_F1): set_quality(0)
	elif Input.is_key_pressed(KEY_F2): set_quality(1)
	elif Input.is_key_pressed(KEY_F3): set_quality(2)

func _downed_near() -> Node3D:
	for n in npcs.values():
		if n.down and n.global_position.distance_to(player.global_position) < 2.4: return n
	for r in remotes.values():
		if r.down and not r.dead and r.global_position.distance_to(player.global_position) < 2.4: return r
	return null

func _take_loot(i: int) -> void:
	var c = loot.get(i)
	if is_instance_valid(c): c.queue_free()
	loot.erase(i)

func dead_count() -> int:
	var d := 0
	for z in zombies:
		if not is_instance_valid(z) or z.state == z.S.DEAD: d += 1
	return d

## ---------- co-op
func _net_setup() -> void:
	player.id = Net.my_id
	player.net_shot.connect(func(d): Net.send_all(d))
	if not Net.online(): return
	Net.message.connect(_on_net)
	Net.peer_joined.connect(_add_remote)
	Net.peer_left.connect(func(id):
		if remotes.has(id): remotes[id].queue_free(); remotes.erase(id))
	Net.host_changed.connect(_on_host_changed)
	Net.status.connect(func(t): if hud: hud.toast(t))
	for id in Net.peers: _add_remote(id, Net.peers[id].name, Net.peers[id].look)
	hud.toast("Room %s · %s" % [Net.code, "you're hosting the zombies" if Net.is_host() else "joined %s's game" % Net.peers.get(Net.host_id, {}).get("name", "the host")])
	if not Net.is_host(): Net.send_host({"k": "sync?"})

func _add_remote(id: int, pname: String, look: String) -> void:
	if remotes.has(id) or not started: return
	var r := CharacterBody3D.new(); r.set_script(REMOTE); r.id = id; r.pname = pname; r.look = look
	add_child(r); r.global_position = spawn_at; remotes[id] = r

func _on_host_changed(id: int) -> void:
	for z in zombies:
		if not is_instance_valid(z): continue
		if id == Net.my_id: z.become_host_sim()
		else: z.puppet = true

func zombie_killed(z: Node, by: int, head: bool) -> void:
	## called where the zombie is simulated (the host, or solo)
	if by == Net.my_id or not Net.online():
		player.kills += 1
		if head: player.headshots += 1
		player.hud_changed.emit()
	else:
		Net.send_to(by, {"k": "kill", "h": head})
	hud.refresh()

func _net_tick(dt: float) -> void:
	if not Net.online(): return
	st_t -= dt
	if st_t <= 0:
		st_t = 0.05
		var p := player.global_position
		Net.send_all({"k": "st", "s": Net.server_ms(), "p": [snappedf(p.x, 0.01), snappedf(p.y, 0.01), snappedf(p.z, 0.01)], "y": snappedf(player.rotation.y, 0.001),
			"pt": snappedf(player.head.rotation.x, 0.01), "g": player.gi, "hp": int(player.health), "dn": player.down, "dd": player.dead})
	if Net.is_host():
		zs_t -= dt
		if zs_t <= 0:
			zs_t = 0.1
			_send_zombies(false, 0)
	if player.dead:
		player.respawn_t += dt
		if player.respawn_t > 8.0:
			player.respawn_t = 0.0; player.respawn(spawn_at); hud.hide_death(); hud.toast("Back at Checkpoint Bravo.")

func _send_zombies(full: bool, to: int) -> void:
	var players := get_tree().get_nodes_in_group("players")
	var batch := []; var now := Net.server_ms()
	for z in zombies:
		if not is_instance_valid(z): continue
		if not full:
			if z.asleep and not z.dirty: continue
			var near := false
			for pl in players:
				if z.global_position.distance_to(pl.global_position) < 180.0: near = true; break
			if not near: continue
			if z.state == z.S.DEAD and not z.dirty: continue
		var p: Vector3 = z.global_position
		batch.append([z.zid, snappedf(p.x, 0.01), snappedf(p.y, 0.01), snappedf(p.z, 0.01), snappedf(z.rotation.y, 0.01), int(z.state), 0 if z.state == z.S.DEAD else 1])
		z.dirty = false
		if batch.size() >= 60:
			_zs_out(batch, now, full, to); batch = []
	if batch.size(): _zs_out(batch, now, full, to)

func _zs_out(batch: Array, now: float, full: bool, to: int) -> void:
	var d := {"k": "zs", "s": now, "z": batch}
	if full:
		d["gone"] = barrels.keys().filter(func(i): return not is_instance_valid(barrels[i]))
		d["loot"] = loot.keys()
		Net.send_to(to, d)
	else: Net.send_all(d)

func _on_net(from: int, d: Dictionary) -> void:
	match d.get("k", ""):
		"st":
			if not remotes.has(from) and Net.peers.has(from): _add_remote(from, Net.peers[from].name, Net.peers[from].look)
			if remotes.has(from): remotes[from].push_state(d)
		"shot":
			if remotes.has(from): remotes[from].shot(d)
		"zs":
			if Net.is_host(): return
			for e in d.z:
				var i := int(e[0])
				if i >= 0 and i < zombies.size() and is_instance_valid(zombies[i]):
					zombies[i].net_state(float(d.s), Vector3(e[1], e[2], e[3]), float(e[4]), int(e[5]), int(e[6]) == 1)
			if d.has("gone"):
				for i in d.gone:
					if barrels.has(int(i)) and is_instance_valid(barrels[int(i)]): barrels[int(i)].queue_free()
				var keep: Array = d.loot.map(func(x): return int(x))
				for i in loot.keys():
					if not keep.has(i): _take_loot(i)
		"sync?":
			if Net.is_host(): _send_zombies(true, from)
		"zhit":
			if not Net.is_host(): return
			var i := int(d.i)
			if i >= 0 and i < zombies.size() and is_instance_valid(zombies[i]):
				var z = zombies[i]; var v: Array = d.v
				z.take_hit(float(d.d), z.global_position + Vector3.UP * float(d.y), Vector3(v[0], v[1], v[2]), remotes.get(from))
		"kill":
			player.kills += 1
			if d.get("h", false): player.headshots += 1
			player.hud_changed.emit()
		"pdmg":
			var f: Array = d.get("f", [0, 0, 0])
			player.hurt(float(d.n), Vector3(f[0], f[1], f[2]))
		"revive":
			player.revived(); hud.toast("%s picked you up." % d.get("by", "A teammate"))
		"bhit":
			if Net.is_host() and barrels.has(int(d.i)) and is_instance_valid(barrels[int(d.i)]):
				barrels[int(d.i)].take_hit(float(d.d), barrels[int(d.i)].global_position, Vector3.UP, null)
		"boom":
			if barrels.has(int(d.i)) and is_instance_valid(barrels[int(d.i)]): barrels[int(d.i)].explode(true)
		"loot":
			_take_loot(int(d.i))

func kills_left() -> int:
	var alive := 0
	for z in zombies:
		if is_instance_valid(z) and z.state != z.S.DEAD: alive += 1
	return alive

func _on_died() -> void:
	if story:
		# reload the last checkpoint
		hud.show_death(false, true)
		await get_tree().create_timer(3.5).timeout
		Net.set_meta("boot", "continue")
		get_tree().reload_current_scene()
		return
	hud.show_death(Net.online())

func _unhandled_input(e: InputEvent) -> void:
	if e is InputEventKey and e.pressed and e.keycode == KEY_ENTER and player and player.dead and not Net.online():
		get_tree().reload_current_scene()

## ---------- automated driving check
func _run_drive_test() -> void:
	await get_tree().create_timer(1.0).timeout
	var c: Node3D = null; var bd := 1e9
	for car in get_tree().get_nodes_in_group("cars"):
		var d: float = car.global_position.distance_to(Vector3(-100, 8, 0))
		if d < bd: bd = d; c = car
	var v = make_vehicle(c)
	await get_tree().physics_frame
	v.global_position = Vector3(-150, world.height_at(-150, 0) + 1.0, 0.0); v.rotation = Vector3(0, -PI / 2, 0)    # facing +x, east along Main St
	v.linear_velocity = Vector3.ZERO
	enter_vehicle(v)
	for f in 60: await get_tree().physics_frame
	print("DRIVE settled y=", snappedf(v.global_position.y - world.height_at(v.global_position.x, v.global_position.z), 0.01), " up=", snappedf(v.global_basis.y.y, 0.01), " contacts=", v.wheels.filter(func(w): return w.contact).size())
	for other in get_tree().get_nodes_in_group("cars"):
		if other.global_position.x > -150 and other.global_position.x < -60 and absf(other.global_position.z) < 8: other.queue_free()
	var z = spawn_zombie("ZA", Vector3(-128, world.height_at(-128, 0.5), 0.5))
	var x0: float = v.global_position.x
	for f in 360:
		v.throttle = 1.0; v.brake = 0.0; v.steer = 0.0
		await get_tree().physics_frame
		if f % 60 == 59: print("DRIVE t=%.1f speed=%.1f km/h pos=%s up=%.2f box=%s" % [(f + 1) / 60.0, v.linear_velocity.length() * 3.6, v.global_position, v.global_basis.y.y, v.box.size])
	print("DRIVE zombie state=", z.state, " (7=dead) hp=", int(z.hp), " car hp=", int(v.hp))
	for f in 120:
		v.throttle = 0.0; v.brake = 1.0
		await get_tree().physics_frame
	print("DRIVE after braking 2s speed=%.1f km/h" % (v.linear_velocity.length() * 3.6))
	for f in 240:
		v.throttle = 0.7; v.steer = 0.45; v.brake = 0
		await get_tree().physics_frame
		if f % 40 == 39: print("DRIVE turn f=%d yaw=%.2f up=%.2f speed=%.1f pos=%s hit=%s" % [f, v.rotation.y, v.global_basis.y.y, v.linear_velocity.length() * 3.6, v.global_position, v.get_colliding_bodies().map(func(b): return b.get_parent().name if b.get_parent() else b.name)])
	print("DRIVE turning: yaw=%.2f up=%.2f speed=%.1f" % [v.rotation.y, v.global_basis.y.y, v.linear_velocity.length() * 3.6])
	for f in 30: v.throttle = 0; v.brake = 1; await get_tree().physics_frame
	for f in 60: await get_tree().physics_frame
	exit_vehicle()
	print("DRIVE exited, player at ", player.global_position, " visible=", player.visible)
	get_tree().quit()

## ---------- automated story run-through: plays every beat with a robot player, logs and screenshots
func _run_story_test() -> void:
	Engine.time_scale = float(OS.get_environment("CS_TIMESCALE")) if OS.get_environment("CS_TIMESCALE") != "" else 3.0
	var shots := OS.get_environment("CS_SHOTS") != ""
	var one_shot := float(OS.get_environment("CS_SHOTDELAY")) if OS.get_environment("CS_SHOTDELAY") != "" else 0.0
	var t0 := Time.get_ticks_msec(); var last_step := ""; var shot_t := 0.0; var kill_t := 0.0; var shot_n := 0
	while Time.get_ticks_msec() - t0 < 1800000:
		await get_tree().create_timer(0.25).timeout
		var D = director
		if chapter.save.step != last_step:
			last_step = chapter.save.step; print("STORY step ", last_step)
			if last_step == "done": break
		if D._choice_open: D.auto_choice(0)
		if D.note_panel.visible: D.close_note()
		if chapter.has_method("robot"): chapter.robot()
		if OS.get_environment("CS_DIETEST") != "" and not Net.has_meta("died_once") and Time.get_ticks_msec() - t0 > 8000:
			Net.set_meta("died_once", 1); print("STORY test: killing the player at ", last_step); player.hurt(999.0, player.global_position); return
		if player.dead: print("STORY player died at ", last_step); break
		player.health = maxf(player.health, 60.0)     # the robot isn't testing difficulty
		# interact with anything in reach of the objective
		if not D.in_cut:
			for it in interacts.duplicate():
				if D.obj_text.begins_with("Search") or it.text.begins_with("Search"):
					player.global_position = it.pos - Vector3.UP * 0.9 + Vector3(0.8, 0, 0); it.cb.call(); interacts.erase(it); break
			# shoot whatever is hunting us, one at a time
			kill_t -= 0.25
			if kill_t <= 0:
				for z in zombies:
					if is_instance_valid(z) and z.state in [z.S.CHASE, z.S.ATTACK, z.S.ALERT] and z.global_position.distance_to(player.global_position) < 60:
						z.take_hit(200.0, z.global_position + Vector3.UP * 1.6, Vector3.FORWARD, player); kill_t = 0.6; break
			# walk (teleport) toward the objective
			if D.obj_target != null and not player.frozen:
				var tp: Vector3 = D.obj_target.global_position if D.obj_target is Node3D else D.obj_target
				var d := player.global_position.distance_to(tp)
				if d > 3.0:
					var step := (tp - player.global_position).normalized() * minf(12.0, d - 2.0)
					var np := player.global_position + step
					if tp.y > 10.5 and d < 25: np = tp + Vector3(1.0, 0.2, 0.5)
					else: np.y = maxf(world.height_at(np.x, np.z), np.y) + 0.3
					player.global_position = np
			elif chapter.save.step == "hold" and D.obj_text.begins_with("Finish"):
				for z in zombies:
					if is_instance_valid(z) and z.state != z.S.DEAD and z.global_position.distance_to(player.global_position) < 70: z.take_hit(500.0, z.global_position + Vector3.UP, Vector3.FORWARD, player)
		if one_shot > 0.0 and Time.get_ticks_msec() - t0 > one_shot * 1000.0:
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_jpg("user://shot_%s.jpg" % OS.get_environment("CS_SHOTSTEP"), 0.88)
			print("STORY shot taken"); break
		if shots:
			shot_t -= 0.25
			if shot_t <= 0:
				shot_t = 6.0 * Engine.time_scale
				await RenderingServer.frame_post_draw
				get_viewport().get_texture().get_image().save_jpg("user://story_%03d_%s.jpg" % [shot_n, last_step], 0.85); shot_n += 1
	print("STORY test finished at ", chapter.save.step, " in ", (Time.get_ticks_msec() - t0) / 1000, " s; zombies spawned=", zombies.size())
	get_tree().quit()

## ---------- automated co-op check (two headless instances against a local server)
func _log(m: String) -> void: print("NET[%s] %s" % [net_test, m])

func _run_net_test() -> void:
	var t0 := Time.get_ticks_msec()
	while remotes.is_empty() or remotes.values()[0].snaps.is_empty():
		await get_tree().create_timer(0.5).timeout
		if Time.get_ticks_msec() - t0 > 120000: _log("FAIL no teammate"); get_tree().quit(1); return
	var r = remotes.values()[0]
	_log("teammate %s seen at %s, host=%s me=%d" % [r.pname, r.global_position, Net.host_id, Net.my_id])
	if net_test == "hostshot":
		# look at the teammate from a few metres away and take a picture
		await get_tree().create_timer(3.0).timeout
		var rp: Vector3 = r.global_position
		var from := rp + Vector3(-4.2, 0, 1.4); from.y = world.height_at(from.x, from.z) + 0.05
		player.global_position = from; player.velocity = Vector3.ZERO
		var to := rp - from; player.rotation.y = atan2(-to.x, -to.z); player.head.rotation.x = -0.06
		for f in 40: await get_tree().physics_frame
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_jpg("user://shot_coop.jpg", 0.9)
		_log("screenshot taken"); Net.leave(); get_tree().quit(); return
	if net_test == "joinidle":
		await get_tree().create_timer(900.0).timeout; get_tree().quit(); return
	if net_test == "host":
		await get_tree().create_timer(2.0).timeout
		var z = zombies[5]
		z.global_position = r.global_position + Vector3(0, 0.1, -5); z._wake(); z.target = r; z.last_seen = r.global_position; z.set_state(z.S.CHASE)
		z.hp = 2000.0; z.runner = true      # tough enough that the teammate goes down before killing it
		var z2 = zombies[6]; z2.global_position = r.global_position + Vector3(4, 0.1, 6); z2._wake(); z2.target = r; z2.last_seen = r.global_position; z2.set_state(z2.S.CHASE)
		_log("sent zombie 5 at the teammate; hp=%d" % int(z.hp))
		var revived := false
		for i in 90:
			await get_tree().create_timer(0.5).timeout
			if i % 4 == 0: _log("z5 hp=%d state=%d dist=%.1f | teammate hp=%d down=%s" % [int(z.hp), z.state, z.global_position.distance_to(r.global_position), int(r.health), r.down])
			if r.down and not revived:
				if z.state != z.S.DEAD: z.take_hit(999.0, z.global_position + Vector3.UP, Vector3.FORWARD, player)
				player.global_position = r.global_position + Vector3(1, 0.2, 0)
				await get_tree().create_timer(2.1).timeout
				Net.send_to(r.id, {"k": "revive", "by": Net.my_name}); r.down = false; revived = true
				_log("revived the teammate")
			if revived and r.health > 0 and not r.down and i > 4:
				await get_tree().create_timer(3.0).timeout
				_log("teammate up with hp=%d; host leaving to test migration" % int(r.health))
				Net.leave(); await get_tree().create_timer(0.5).timeout; get_tree().quit(); return
		_log("FAIL teammate never went down"); get_tree().quit(1)
	else:
		var z = zombies[5]; var shot := 0; var start_pos: Vector3 = z.global_position
		for i in 200:
			await get_tree().create_timer(0.25).timeout
			var d: float = z.global_position.distance_to(player.global_position)
			if i % 8 == 0: _log("z5 puppet=%s pos moved %.1f m, dist=%.1f state=%d | me hp=%d down=%s" % [z.puppet, z.global_position.distance_to(start_pos), d, z.state, int(player.health), player.down])
			var z2 = zombies[6]
			if z2.state != z2.S.DEAD and z2.global_position.distance_to(player.global_position) < 9.0 and shot < 6 and not player.down:
				var to2: Vector3 = (z2.global_position + Vector3.UP * 1.6) - player.cam.global_position
				player.rotation.y = atan2(-to2.x, -to2.z); player.head.rotation.x = atan2(to2.y, Vector2(to2.x, to2.z).length())
				await get_tree().physics_frame
				player.cool = 0.0; player.spread_now = 0.0; player._try_fire(); shot += 1
				_log("fired at z6's head (shot %d)" % shot)
			elif d < 7.0 and shot < 3 and not player.down:
				# aim at its chest and fire the pistol
				var to: Vector3 = (z.global_position + Vector3.UP * 1.2) - player.cam.global_position
				player.rotation.y = atan2(-to.x, -to.z); player.head.rotation.x = atan2(to.y, Vector2(to.x, to.z).length())
				await get_tree().physics_frame
				player.cool = 0.0; player.spread_now = 0.0; player._try_fire(); shot += 1
				_log("fired at z5 (shot %d)" % shot)
			if player.down: break
		while player.down: await get_tree().create_timer(0.25).timeout
		_log("got up: hp=%d kills=%d" % [int(player.health), player.kills])
		var t1 := Time.get_ticks_msec()
		while Net.host_id != Net.my_id:
			await get_tree().create_timer(0.25).timeout
			if Time.get_ticks_msec() - t1 > 30000: _log("FAIL no migration"); get_tree().quit(1); return
		await get_tree().create_timer(1.0).timeout
		var sims := zombies.filter(func(q): return is_instance_valid(q) and not q.puppet).size()
		_log("MIGRATED: I'm the host now, simulating %d/%d zombies; remotes=%d" % [sims, zombies.size(), remotes.size()])
		get_tree().quit()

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
