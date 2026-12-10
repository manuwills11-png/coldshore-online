extends Node
## THE CORDON, Part One: "Day Six". One continuous stretch of play from the night drive to dusk on the harbor road.
## Each beat is a step; finishing a step saves a checkpoint, and dying reloads the last one.

var game: Node
var D: Node                 # director
var W: Node                 # world builder
var P: CharacterBody3D      # player
var save := {}              # step, flags, player state
const SAVE_PATH := "user://story_day6.json"
const NPC := preload("res://scripts/story/npc.gd")
const STEPS := ["drive", "wreck", "hollow", "eli", "dawn", "bravo", "hold", "clinic", "goodbye", "dusk", "done"]

# places (metres; x east, z south)
const WOMAN := Vector3(-36.4, 0, 319.4)
const CRASH_TREE := Vector3(-30.5, 0, 336.0)
const ELI_HOUSE := Vector3(-26.34, 0, 215.51)
const PORCH := Vector3(-17.6, 0, 216.6)
const DOOR := Vector3(-20.6, 0, 216.2)
const BRAVO := Vector3(-246, 0, -2)
const BRAVO_COVER := Vector3(-214, 0, 3)
const CLINIC_DOOR := Vector3(37.5, 0, -25.0)          # in front of the porch steps (from tools/scan_vic)
const HARBOR_RD := Vector3(150, 0, 60)

var car: Node3D
var flasher: OmniLight3D
var walter_door := false

func start(from_save: bool) -> void:
	game = get_parent(); D = game.director; W = game.world; P = game.player
	if from_save and FileAccess.file_exists(SAVE_PATH):
		save = JSON.parse_string(FileAccess.get_file_as_string(SAVE_PATH))
	else:
		save = {"step": "drive", "flags": {}, "bg": game.background, "look": Net.my_look}
	game.background = save.get("bg", "mechanic"); D.look = save.get("look", Net.my_look)
	_restore_player()
	call("s_" + save.step)

func checkpoint(step: String) -> void:
	save.step = step
	save.player = {"hp": P.health, "owned": P.owned, "ammo": P.guns.map(func(g): return [g.ammo, g.reserve]), "torch": P.has_torch}
	save.party = game.npcs.keys().filter(func(k): return game.npcs[k].mode == "follow")
	FileAccess.open(SAVE_PATH, FileAccess.WRITE).store_string(JSON.stringify(save))
	print("STORY checkpoint ", step, " t=", Time.get_ticks_msec() / 1000, " hp=", int(P.health), " party=", save.party)
	game.hud.toast("Checkpoint")

func _restore_player() -> void:
	var ps: Dictionary = save.get("player", {})
	P.owned = ps.get("owned", [true, false, false]).duplicate()
	var am: Array = ps.get("ammo", [[4, 0], [0, 0], [0, 0]])
	for i in P.guns.size():
		P.guns[i].ammo = int(am[i][0]); P.guns[i].reserve = int(am[i][1])
	P.health = float(ps.get("hp", 100.0))
	P.has_torch = bool(ps.get("torch", false))
	P._equip(0)
	for who in save.get("party", []): _companion(who)

func flag(k: String, v = null):
	if v == null: return save.flags.get(k)
	save.flags[k] = v

func next(step: String) -> void:
	checkpoint(step); call("s_" + step)

func ground(p: Vector3) -> Vector3:
	## outdoor spots are given with y = 0 and land on the terrain; indoor spots carry their floor height
	return p if p.y != 0.0 else Vector3(p.x, W.height_at(p.x, p.z), p.z)

## ---------- people
func npc(who: String, mdl := "", armed := true) -> Node3D:
	if game.npcs.has(who): return game.npcs[who]
	var n := CharacterBody3D.new(); n.set_script(NPC); n.setup(who, mdl, armed)
	game.add_child(n); game.npcs[who] = n
	match who:
		"REY": n.gun_dmg = 45.0; n.gun_rate = 0.55; n.gun_sfx = "rifle"; n.slot = 1
		"ELI": n.gun_dmg = 28.0; n.gun_rate = 1.1; n.slot = 0
		"JUN": n.gun_dmg = 26.0; n.gun_rate = 1.2; n.slot = 2
		"MIA": n.slot = 3
	return n

func _companion(who: String) -> void:
	var n := npc(who, "", who != "MIA")
	n.mode = "follow"; n.place(P.global_position + Vector3(randf_range(-2, 2), 0.2, 2.5), P.rotation.y)

func put_player(p: Vector3, yaw: float) -> void:
	P.global_position = ground(p) + Vector3.UP * 0.1; P.rotation.y = yaw; P.head.rotation = Vector3.ZERO; P.velocity = Vector3.ZERO

func yaw_to(from: Vector3, to: Vector3) -> float:
	return atan2(-(to.x - from.x), -(to.z - from.z))

func zombie(kind: String, p: Vector3, st: String, run := false, yaw := 0.0) -> Node:
	var z = game.spawn_zombie(kind, ground(p), run)
	z.rotation.y = yaw
	match st:
		"feed": z.set_state(z.S.FEED)
		"idle": z.set_state(z.S.IDLE)
		"chase": z.target = P; z.last_seen = P.global_position; z.set_state(z.S.CHASE)
	return z

func clear_zombies() -> void:
	for z in game.zombies:
		if is_instance_valid(z): z.queue_free()
	game.zombies.clear()

## =====================================================================================
## 1. THE DRIVE (night, rain)
func s_drive() -> void:
	game.set_time(23.4); game.set_rain(true)
	put_player(Vector3(-60, 0, 420), 0)
	car = W.clone_of("car:Car"); game.add_child(car)
	var tree: Node3D = W.clone_of("trees:Oak"); game.add_child(tree); tree.global_position = ground(CRASH_TREE) - Vector3.UP * 0.2; tree.scale = Vector3.ONE * 1.25
	var hl := SpotLight3D.new(); hl.light_color = Color(1, 0.95, 0.8); hl.light_energy = 6; hl.spot_range = 60; hl.spot_angle = 28; hl.shadow_enabled = true
	hl.position = Vector3(0, 0.75, -2.2); car.add_child(hl)
	var woman = zombie("ZB", WOMAN, "idle"); woman.scripted = true; woman.held = true
	flag("woman_id", woman.zid)
	D.cut_begin(false)
	await D.fade(1.0, 0.01)
	var a := ground(Vector3(-84, 0, 490)); var b := ground(Vector3(-41.5, 0, 336))
	var dir := (b - a).normalized()
	var put := func(p: Vector3, yaw: float): car.global_position = p + Vector3.UP * 0.05; car.rotation = Vector3(0, yaw, 0)
	var yaw0 := yaw_to(a, b)
	put.call(a, yaw0)
	await D.card("Calder County, Oregon", "Day six of the quarantine", 3.0)
	# wide: headlights coming down the hill in the rain
	var T := 15.0
	var dt_box := [0.0]          # lambdas capture locals by value, so the clock lives in an array
	var mover := func(dt):
		dt_box[0] += dt
		var k := clampf(dt_box[0] / T, 0, 1)
		var p: Vector3 = a.lerp(b, k); p.y = W.height_at(p.x, p.z)
		put.call(p, yaw0)
	game.tick_hooks.append(mover)
	D.shot(D.cam_look(ground(Vector3(-20, 0, 400)) + Vector3(0, 9, 0), a), D.cam_look(ground(Vector3(-25, 0, 395)) + Vector3(0, 6, 0), a.lerp(b, 0.25)), 6.0)
	D.fade(0.0, 2.0)
	await D.line("p_hart", "Radio")
	# behind the car, then inside
	var chase := func(): return D.cam_look(car.global_position - dir * 7.5 + Vector3.UP * 2.6, car.global_position + dir * 20 + Vector3.UP)
	D.shot(chase, chase, 4.0, 55, 58)
	D.line("p_sam", "Phone")
	await D.wait(4.0)
	var inside := func(): return D.cam_look(car.global_position + Vector3.UP * 1.15 - dir * 0.2 + car.global_basis.x * -0.35, car.global_position + dir * 40 + Vector3.UP)
	D.shot(inside, inside, 30.0, 62, 62)
	await D.until_quiet()
	await D.line("p_pickup")
	while dt_box[0] < T - 2.2: await get_tree().process_frame
	await D.line("p_woman", "Master", 0.0)
	# she turns; swerve
	game.tick_hooks.erase(mover)
	woman.rotation.y = yaw_to(woman.global_position, car.global_position)
	woman.anim.play("Alert")
	var swerve_from := car.global_position; var tree_p := ground(CRASH_TREE)
	var s_t := 0.0
	game.player.audio_misc.stream = load("res://assets/sfx/ricochet.wav")
	while s_t < 0.9:
		var k := s_t / 0.9
		var p := swerve_from.lerp(tree_p - dir * 1.8, k * (2 - k)); p.y = W.height_at(p.x, p.z)
		put.call(p, yaw0 + k * 0.9)
		await get_tree().process_frame; s_t += get_process_delta_time()
	Fx.sound_at(game.fx, load("res://assets/sfx/explosion.wav"), car.global_position, -6, 20)
	game.player.shake = 1.0
	await D.fade(1.0, 0.06)
	hl.light_energy = 1.5; hl.rotation.x = -0.3
	await D.wait(2.5)
	D.cut_end()
	next("wreck")

## 2. THE WRECK
func s_wreck() -> void:
	game.set_time(23.6); game.set_rain(true)
	if car == null:
		car = W.clone_of("car:Car"); game.add_child(car)
		car.global_position = ground(CRASH_TREE) + Vector3(-1.2, 0.05, 1.6); car.rotation.y = yaw_to(Vector3(-84, 0, 490), Vector3(-41.5, 0, 336)) + 0.9
		var tree: Node3D = W.clone_of("trees:Oak"); game.add_child(tree); tree.global_position = ground(CRASH_TREE) - Vector3.UP * 0.2; tree.scale = Vector3.ONE * 1.25
	var woman: Node = null
	for z in game.zombies:
		if is_instance_valid(z) and z.zid == flag("woman_id"): woman = z
	if woman == null: woman = zombie("ZB", WOMAN, "idle")
	woman.held = true; woman.scripted = true
	var wake := car.global_position + car.global_basis.x * 2.2
	put_player(wake, yaw_to(wake, woman.global_position)); P.head.rotation.x = 0.35
	P.health = 55.0; P.limp = 1.0; P.frozen = true
	await D.fade(1.0, 0.01)
	D.fade(0.0, 3.0)
	await D.wait(2.0)
	await D.line("p_getup")
	P.frozen = false
	D.objective("Search the car", car)
	game.add_interact(car.global_position + car.global_basis.x * 1.2 + Vector3.UP, "Search the glovebox", func(): flag("glove", true))
	while not flag("glove"): await D.wait(0.2)
	P.owned[0] = true; P.guns[0].ammo = 4; P.guns[0].reserve = 0; P._equip(0)
	P.has_torch = true; P.torch.light_energy = 3.5
	P.hud_changed.emit()
	await D.line("p_glove")
	D.objective("")
	# she's coming
	woman.held = false; woman.scripted = false; woman.target = P; woman.last_seen = P.global_position; woman.set_state(woman.S.CHASE)
	game.hud.toast("Aim for the head.  (Right mouse to aim)")
	while woman.state != woman.S.DEAD: await D.wait(0.2)
	await D.wait(1.2)
	await D.line("p_after")
	await D.wait(0.8)
	next("hollow")

## 3. HOLLOW ROAD (stealth)
func s_hollow() -> void:
	game.set_time(23.8); game.set_rain(true)
	P.has_torch = true
	if P.global_position.distance_to(ground(CRASH_TREE)) > 30: put_player(ground(CRASH_TREE) + Vector3(4, 0, -6), yaw_to(CRASH_TREE, ELI_HOUSE))
	_flasher()
	# the dead along the road, in yards and on the street
	zombie("ZA", Vector3(-6, 0, 298), "idle", false, 2.0)
	zombie("ZC", Vector3(-31, 0, 276), "feed"); zombie("ZD", Vector3(-29.5, 0, 277.2), "feed")
	zombie("ZB", Vector3(-12, 0, 256), "idle", false, -1.2)
	zombie("ZA", Vector3(-36, 0, 244), "idle", false, 0.5)
	zombie("ZD", Vector3(4, 0, 236), "idle", false, 3.0)
	zombie("ZC", Vector3(-4, 0, 222), "feed")
	await D.wait(1.0)
	await D.line("p_light")
	D.objective("Follow the light. Stay low: hold Ctrl to crouch, and keep the torch off (F) near them", flasher)
	await D.reach(ground(PORCH), 4.0)
	D.objective("")
	next("eli")

func _flasher() -> void:
	flasher = OmniLight3D.new(); flasher.light_color = Color(1, 0.85, 0.55); flasher.omni_range = 9; flasher.shadow_enabled = false
	game.add_child(flasher); flasher.global_position = ground(ELI_HOUSE) + Vector3(5.2, 3.2, 0.6)
	var tw := flasher.create_tween().set_loops()
	for ch in ["...", "---", "..."]:     # S O S
		for c in ch:
			tw.tween_property(flasher, "light_energy", 5.0, 0.05); tw.tween_interval(0.25 if c == "." else 0.7)
			tw.tween_property(flasher, "light_energy", 0.0, 0.05); tw.tween_interval(0.3)
		tw.tween_interval(0.6)
	tw.tween_interval(1.4)

## 4. ELI
func s_eli() -> void:
	game.set_time(0.1); game.set_rain(true)
	if flasher == null: _flasher()
	put_player(ground(PORCH) + Vector3(4.5, 0, 0.5), yaw_to(PORCH, DOOR))
	for z in game.zombies:
		if is_instance_valid(z) and z.global_position.distance_to(ground(PORCH)) < 18 and z.state != z.S.DEAD: z.queue_free()
	var e := npc("ELI")
	e.place(ground(DOOR) + Vector3(0.6, 0, 0), yaw_to(DOOR, P.global_position)); e.force_anim = "Aim"
	var lantern := OmniLight3D.new(); lantern.light_color = Color(1, 0.7, 0.4); lantern.light_energy = 1.6; lantern.omni_range = 7; lantern.shadow_enabled = true
	game.add_child(lantern); lantern.global_position = ground(PORCH) + Vector3(-1.5, 1.1, 1.2)
	flasher.queue_free(); flasher = null
	D.cut_begin()
	D.shot(D.cam_look(P.cam.global_position, e.global_position + Vector3.UP * 1.5), D.cam_look(P.cam.global_position + Vector3(-0.3, 0, 0), e.global_position + Vector3.UP * 1.5), 3)
	await D.line("e_door")
	e.force_anim = ""; e.walk_to(ground(PORCH) + Vector3(0.8, 0, 0)); e.face_to = P.global_position
	await D.line("e_inside")
	put_player(ground(PORCH) + Vector3(2.0, 0, 0.3), yaw_to(PORCH, DOOR))
	D.shot(D.cam_at(e, 1.6, 0.35), D.cam_at(e, 1.35, 0.25), 6)
	await D.line("e_name")
	await D.line("e_bg_" + game.background)
	var c: int = await D.choose(["e_c_sam", "e_c_why"])
	D.shot(D.cam_at(e, 2.2, -0.5, 1.6), D.cam_at(e, 2.0, -0.4, 1.6), 8)
	await D.line("e_r_sam" if c == 0 else "e_r_why")
	# a thump from inside
	Fx.sound_at(game.fx, load("res://assets/sfx/flesh.wav"), ground(DOOR) + Vector3(-2, 1, 0), 4, 6)
	await D.wait(0.6)
	Fx.sound_at(game.fx, load("res://assets/sfx/groan3.wav"), ground(DOOR) + Vector3(-2, 1, 0), 0, 6)
	D.shot(D.cam_look(ground(PORCH) + Vector3(1.5, 1.6, 2.2), ground(DOOR) + Vector3.UP * 1.4), D.cam_look(ground(PORCH) + Vector3(1.2, 1.5, 1.6), ground(DOOR) + Vector3.UP * 1.3), 5)
	await D.line("e_thump")
	D.shot(D.cam_at(e, 1.4, 0.3, 1.5), D.cam_at(e, 1.2, 0.2, 1.5), 10)
	await D.line("e_bit")
	await D.line("e_cant")
	var c2: int = await D.choose(["e_c_me", "e_c_him"])
	flag("walter", "you" if c2 == 0 else "eli")
	if c2 == 0:
		await D.line("e_name_w")
		D.shot(D.cam_look(ground(PORCH) + Vector3(3, 1.7, -1.5), ground(DOOR) + Vector3.UP * 1.4), D.cam_look(ground(PORCH) + Vector3(2.4, 1.6, -1.0), ground(DOOR) + Vector3.UP * 1.4), 4)
		await D.fade(1.0, 1.2)
		await D.wait(1.0)
		Fx.sound_at(game.fx, load("res://assets/sfx/groan1.wav"), ground(DOOR), -2, 6)
		await D.wait(2.4)
		await D.line("e_night_w")
		await D.wait(0.6)
		Fx.sound_at(game.fx, load("res://assets/sfx/pistol.wav"), ground(DOOR), 0, 20)
		P.guns[0].ammo = maxi(P.guns[0].ammo - 1, 0)
		await D.wait(2.0)
	else:
		await D.line("e_yeah")
		e.walk_to(ground(DOOR) + Vector3(-0.5, 0, 0))
		D.shot(D.cam_look(ground(PORCH) + Vector3(3, 1.6, 1.0), e.global_position + Vector3.UP * 1.3), D.cam_look(ground(PORCH) + Vector3(3.2, 1.6, 1.2), ground(DOOR) + Vector3.UP * 1.3), 4)
		await D.wait(3.0)
		e.visible = false
		await D.wait(3.5)
		Fx.sound_at(game.fx, load("res://assets/sfx/pistol.wav"), ground(DOOR), 0, 20)
		await D.wait(4.0)
		e.visible = true; e.place(ground(DOOR) + Vector3(0.6, 0, 0), yaw_to(DOOR, P.global_position))
		D.shot(D.cam_at(e, 1.5, 0.25, 1.5), D.cam_at(e, 1.3, 0.2, 1.5), 6)
		await D.line("e_after")
	if c2 == 0:
		D.fade(0.0, 1.5)
		D.shot(D.cam_at(e, 1.5, 0.3, 1.5), D.cam_at(e, 1.3, 0.25, 1.5), 6)
		await D.line("e_after")
	await D.line("e_wait")
	await D.fade(1.0, 1.5)
	lantern.queue_free()
	D.cut_end()
	await D.card("", "Five hours later", 2.0)
	e.mode = "follow"
	next("dawn")

## 5. DAWN: the walk into Greywater
func s_dawn() -> void:
	game.set_time(6.3); game.set_rain(false)
	P.torch.light_energy = 0.0
	if not game.npcs.has("ELI") or game.npcs.ELI.mode != "follow": _companion("ELI")
	put_player(ground(PORCH) + Vector3(3, 0, -1), yaw_to(PORCH, Vector3(0, 0, 150)))
	game.npcs.ELI.place(ground(PORCH) + Vector3(2, 0, 1.5), P.rotation.y)
	await D.fade(0.0, 2.0)
	await D.line("d_plan")
	D.objective("Checkpoint Bravo, west of town", ground(BRAVO_COVER))
	game.talk_lines["ELI"] = ["t_e1", "t_e2", "t_e3", "t_e4", "t_e5"]
	# scattered dead in the yards, a feeding pack at the crossroads, scraps of ammo on the way
	zombie("ZA", Vector3(14, 0, 150), "idle", false, 1.0); zombie("ZC", Vector3(-12, 0, 120), "feed")
	for i in 7: zombie(["ZA", "ZB", "ZC", "ZD"][i % 4], Vector3(-58 + randf_range(-4, 4), 0, 3 + randf_range(-3, 3)), "feed")
	zombie("ZB", Vector3(-48, 0, -12), "idle", false, 1.4); zombie("ZD", Vector3(-70, 0, 14), "idle", false, -2.0)
	zombie("ZA", Vector3(-120, 0, 9), "idle", false, 0.0); zombie("ZC", Vector3(-160, 0, -8), "feed")
	game.add_pickup(ground(Vector3(-3, 0, 101)) + Vector3.UP * 0.9, "Pistol rounds", func(): P.guns[0].reserve += 8; P.hud_changed.emit())
	game.add_pickup(ground(Vector3(-109, 0, -9)) + Vector3.UP * 0.9, "Pistol rounds", func(): P.guns[0].reserve += 8; P.hud_changed.emit())
	game.add_pickup(ground(Vector3(4, 0, 96)) + Vector3.UP * 1.0, "Note on a windshield", func(): D.note("Note under a wiper", "Dad,\n\nWent to the clinic with Mrs. Hale, her leg is bad. The radio says Bravo is letting people through if you're not sick.\n\nDON'T drink the tap water. Boil everything.\n\nI love you. Come find us.\n— Katie"))
	var warned := false
	while P.global_position.x > -205:
		if not warned and P.global_position.distance_to(ground(Vector3(-58, 0, 3))) < 45:
			warned = true; D.bark("d_low")
		await D.wait(0.3)
	game.talk_lines.erase("ELI")
	await D.line("b_shots")
	next("bravo")

## 6. CHECKPOINT BRAVO: the execution
func s_bravo() -> void:
	game.set_time(7.4); game.set_rain(false)
	if not game.npcs.has("ELI") or game.npcs.ELI.mode != "follow": _companion("ELI")
	for z in game.zombies:
		if is_instance_valid(z) and z.global_position.distance_to(ground(BRAVO)) < 70: z.queue_free()
	for c in get_tree().get_nodes_in_group("cars"):
		if c.global_position.distance_to(ground(BRAVO_COVER)) < 22.0 or c.global_position.distance_to(ground(BRAVO)) < 16.0: c.queue_free()
	var e: Node3D = game.npcs.ELI
	var rey := npc("REY"); var kes := npc("KES", "DIAZ"); var tom := npc("TOM", "PM2", false); var mia := npc("MIA", "MIA", false)
	var s1 := npc("SOL1", "DIAZ"); var s2 := npc("SOL2", "PM1")
	var wall := ground(Vector3(-251, 0, -7))
	tom.place(wall + Vector3(1.0, 0, 0), yaw_to(wall, BRAVO_COVER)); tom.force_anim = "Idle"
	mia.place(wall + Vector3(1.0, 0, 1.0), yaw_to(wall, BRAVO_COVER)); mia.force_anim = "Idle"
	kes.place(wall + Vector3(5.5, 0, 0.6), yaw_to(wall + Vector3(5.5, 0, 0.6), wall)); kes.force_anim = "Idle"
	rey.place(wall + Vector3(6.5, 0, 3.2), yaw_to(wall + Vector3(6.5, 0, 3.2), wall)); rey.force_anim = "Idle"
	s1.place(wall + Vector3(3.5, 0, -2.5), yaw_to(wall + Vector3(3.5, 0, -2.5), wall)); s1.force_anim = "Aim"
	s2.place(wall + Vector3(7.5, 0, -1.0), yaw_to(wall + Vector3(7.5, 0, -1.0), wall)); s2.force_anim = "Aim"
	put_player(BRAVO_COVER, yaw_to(BRAVO_COVER, wall)); e.place(BRAVO_COVER + Vector3(1.2, 0, 1.4), P.rotation.y)
	D.cut_begin()
	var over: Transform3D = D.cam_look(wall + Vector3(17.0, 1.9, 7.0), wall + Vector3(3.0, 1.0, 0.5))
	D.shot(over, D.cam_look(wall + Vector3(13.0, 1.7, 5.5), wall + Vector3(3.2, 1.0, 0.5)), 5, 42, 36)
	await D.line("b_kes1")
	D.shot(D.cam_at(tom, 1.8, 0.4, 1.0, 0.9), D.cam_at(tom, 1.6, 0.3, 1.0, 0.9), 4)
	await D.line("b_tom1")
	D.shot(D.cam_at(kes, 1.8, -0.4), D.cam_at(kes, 1.6, -0.3), 3)
	await D.line("b_kes2")
	D.shot(D.cam_at(rey, 1.7, 0.4), D.cam_at(rey, 1.5, 0.3), 3)
	await D.line("b_rey1")
	await D.line("b_kes3")
	await D.wait(0.6)
	await D.line("b_rey2")
	D.shot(D.cam_at(kes, 2.4, 0.9, 1.5), D.cam_at(kes, 2.2, 0.8, 1.5), 4)
	await D.line("b_kes4")
	kes.face(mia.global_position); kes.force_anim = "Aim"
	D.shot(D.cam_look(mia.global_position + Vector3(2.2, 1.0, 1.6), mia.global_position + Vector3.UP * 0.7), D.cam_look(mia.global_position + Vector3(1.8, 1.0, 1.3), mia.global_position + Vector3.UP * 0.7), 2.5)
	await D.line("b_mia", "Master", 0.0)
	rey.face(kes.global_position); rey.force_anim = "Aim"
	D.shot(D.cam_look(rey.global_position + Vector3(-2.0, 1.5, 2.2), kes.global_position + Vector3.UP * 1.2), D.cam_look(rey.global_position + Vector3(-1.6, 1.5, 1.8), kes.global_position + Vector3.UP * 1.2), 1.6)
	await D.wait(0.5)
	rey._fire_at_point(kes.global_position + Vector3.UP * 1.4)
	kes.force_anim = "Down"
	await D.wait(1.0)
	s1.face(rey.global_position)
	await D.line("b_sol")
	# soldiers run; generator noise draws the dead
	for s in [s1, s2]: s.force_anim = ""; s.walk_to(ground(Vector3(-330, 0, s.global_position.z)), true)
	await D.line("b_go")
	tom.force_anim = ""; mia.force_anim = ""
	tom.walk_to(ground(Vector3(-180, 0, -60)), true); mia.walk_to(ground(Vector3(-179, 0, -58)), true)
	await D.wait(1.0)
	D.shot(D.cam_at(rey, 3.2, -0.9, 1.7), D.cam_at(rey, 3.6, -1.1, 1.9), 5)
	await D.line("b_hold")
	D.cut_end()
	for n in [s1, s2, tom, mia]:
		var wr: WeakRef = weakref(n)
		get_tree().create_timer(12.0).timeout.connect(func():
			var o = wr.get_ref()
			if o: o.visible = false)
	flag("kessler_dead", true)
	next("hold")

## 7. HOLD THE CHECKPOINT
func s_hold() -> void:
	game.set_time(7.6)
	for k in ["TOM", "MIA", "SOL1", "SOL2"]:
		if game.npcs.has(k): game.npcs[k].queue_free(); game.npcs.erase(k)
	if not game.npcs.has("KES"):
		var kes := npc("KES", "DIAZ"); kes.place(ground(Vector3(-245.5, 0, -6.4)), 0); kes.force_anim = "Down"
	if not game.npcs.has("ELI") or game.npcs.ELI.mode != "follow": _companion("ELI")
	var rey := npc("REY"); rey.mode = "follow"; rey.force_anim = ""
	if P.global_position.distance_to(ground(BRAVO)) > 40: put_player(ground(BRAVO) + Vector3(6, 0, 2), yaw_to(BRAVO, BRAVO_COVER))
	rey.place(ground(BRAVO) + Vector3(5, 0, -2), P.rotation.y)
	D.objective("Hold the checkpoint with Reyes", null)
	var t := 0.0; var wave := 0
	var spawns := [Vector3(-190, 0, 8), Vector3(-200, 0, -30), Vector3(-205, 0, 34), Vector3(-280, 0, 40), Vector3(-160, 0, -4)]
	while t < 60.0:
		if t >= wave * 9.5 and wave < 7:
			var n := 3 + wave / 2
			for i in n:
				var sp: Vector3 = spawns[(wave + i) % spawns.size()] + Vector3(randf_range(-4, 4), 0, randf_range(-4, 4))
				zombie(["ZA", "ZB", "ZC", "ZD"][randi() % 4], sp, "chase", wave >= 3 and i == 0)
			if wave == 0: D.bark("x_r_here")
			if wave == 4: D.bark("d_lot")
			wave += 1
		game.hud.timer_text = "HOLD THE CHECKPOINT  %d" % int(ceil(60.0 - t))
		await D.wait(0.25); t += 0.25
		if P.dead: return
	game.hud.timer_text = ""
	D.bark("b_last")
	D.objective("Finish the stragglers")
	while game.alive_near(P.global_position, 70.0) > 0:
		await D.wait(0.4)
		if P.dead: return
	D.objective("")
	await D.wait(1.0)
	D.cut_begin()
	var e: Node3D = game.npcs.ELI
	rey.mode = "script"; rey.place(P.global_position - P.global_basis.z * 2.4, P.rotation.y + PI)
	e.mode = "script"; e.place(P.global_position - P.global_basis.z * 2.0 + P.global_basis.x * 1.8, P.rotation.y + PI); e.face_to = rey.global_position
	D.shot(D.cam_at(rey, 1.7, 0.4), D.cam_at(rey, 1.45, 0.3), 9)
	await D.line("b_sgt")
	D.shot(D.cam_at(e, 1.5, 0.3), D.cam_at(e, 1.4, 0.2), 3)
	await D.line("b_des")
	D.shot(D.cam_at(rey, 1.5, -0.3), D.cam_at(rey, 1.4, -0.2), 4)
	await D.line("b_con")
	var c: int = await D.choose(["b_c_sam", "b_c_shot"])
	await D.line("b_r_sam" if c == 0 else "b_r_shot")
	D.shot(D.cam_at(rey, 1.3, 0.6, 1.3, 1.2), D.cam_at(rey, 1.2, 0.5, 1.3, 1.2), 6)
	await D.line("b_gun")
	P.owned[2] = true; P.guns[2].ammo = 6; P.guns[2].reserve = 12; P._equip(2)
	await D.line("b_clinic")
	await D.line("b_bleed")
	D.cut_end()
	rey.mode = "follow"; e.mode = "follow"; e.face_to = null
	game.hud.toast("Remington 870 · 2 to switch")
	next("clinic")

## 8. GREYWATER CLINIC (dark, rain)
func s_clinic() -> void:
	game.set_time(13.2); game.set_rain(true)
	for who in ["ELI", "REY"]:
		if not game.npcs.has(who) or game.npcs[who].mode != "follow": _companion(who)
	if P.global_position.distance_to(ground(BRAVO)) > 60 and P.global_position.distance_to(ground(CLINIC_DOOR)) > 60:
		put_player(ground(BRAVO) + Vector3(10, 0, 0), yaw_to(BRAVO, CLINIC_DOOR))
	D.objective("Greywater Clinic", ground(CLINIC_DOOR))
	# a few dead in the streets on the way, more inside
	zombie("ZB", Vector3(-80, 0, -20), "idle"); zombie("ZA", Vector3(-30, 0, -14), "feed"); zombie("ZC", Vector3(-28, 0, -12.5), "feed")
	for p in game.clinic_spots():
		zombie(["ZA", "ZB", "ZC", "ZD"][randi() % 4], p, "idle" if randf() < 0.6 else "feed", false, randf() * TAU)
	await D.reach(ground(CLINIC_DOOR), 6.0)
	await D.line("c_power")
	await D.line("c_lights")
	game.indoor_dark(true)
	D.objective("Find whoever is upstairs", game.clinic_upstairs())
	await D.reach(game.clinic_upstairs(), 4.5)
	next("goodbye")

## 9. JUNE, TOM AND MIA
func s_goodbye() -> void:
	game.set_time(13.6); game.set_rain(true); game.indoor_dark(true)
	for who in ["ELI", "REY"]:
		if not game.npcs.has(who) or game.npcs[who].mode != "follow": _companion(who)
	for z in game.zombies:
		if is_instance_valid(z) and z.global_position.distance_to(game.clinic_upstairs()) < 14: z.queue_free()
	var up: Vector3 = game.clinic_upstairs()
	var room: Dictionary = game.clinic_room()
	put_player(room.player, yaw_to(room.player, room.june))
	var jun := npc("JUN"); jun.place(room.june, yaw_to(room.june, room.player)); jun.force_anim = "Aim"
	var tom := npc("TOM", "PM2", false); tom.place(room.tom, yaw_to(room.tom, room.player)); tom.force_anim = "Sit"; tom.visible = true
	var mia := npc("MIA", "MIA", false); mia.place(room.mia, yaw_to(room.mia, room.tom)); mia.force_anim = "Idle"; mia.visible = true
	var e: Node3D = game.npcs.ELI; var rey: Node3D = game.npcs.REY
	e.mode = "script"; rey.mode = "script"
	e.place(room.player + Vector3(-1.0, 0, 1.2), P.rotation.y); rey.place(room.player + Vector3(1.0, 0, 1.0), P.rotation.y)
	var lamp := OmniLight3D.new(); lamp.light_color = Color(1, 0.75, 0.5); lamp.light_energy = 1.3; lamp.omni_range = 6; lamp.shadow_enabled = true
	game.add_child(lamp); lamp.global_position = room.tom + Vector3(0.6, 1.2, 0.6)
	D.cut_begin()
	D.shot(D.cam_look(P.cam.global_position, jun.global_position + Vector3.UP * 1.5), D.cam_look(P.cam.global_position, jun.global_position + Vector3.UP * 1.55), 3)
	await D.line("c_june1")
	jun.force_anim = ""; jun.face_to = P.global_position
	D.shot(D.cam_at(jun, 1.5, 0.35), D.cam_at(jun, 1.3, 0.25), 7)
	await D.line("c_june2")
	await D.line("c_june3")
	D.shot(D.cam_at(tom, 1.5, 0.4, 1.1, 1.0), D.cam_at(tom, 1.3, 0.3, 1.1, 1.0), 9)
	await D.line("c_tom1")
	await D.line("c_tom2")
	var c: int = await D.choose(["c_c_prom", "c_c_hang"])
	flag("promise", c == 0)
	await D.line("c_tom_ty" if c == 0 else "c_tom_no")
	D.shot(D.cam_at(jun, 1.6, -0.4), D.cam_at(jun, 1.4, -0.3), 10)
	await D.line("c_sam1")
	await D.line("c_sam2")
	await D.note("Sam's badge and note", "[b]HALDEN BIOMEDICAL — STATION NINE\nSAM — Research Technician II\nAccess: Level 3[/b]\n\n—\n\nIf you're reading this, you didn't listen. Good. I need you.\n\nDon't trust the soldiers and don't trust anyone from Halden. Go to the harbor and find Dara Okoye at the Union hall. She knows what I found.\n\nThere's a tape. Listen to it somewhere quiet.\n\n— S.")
	D.shot(D.cam_at(rey, 1.5, 0.3), D.cam_at(rey, 1.4, 0.2), 4)
	await D.line("c_dara")
	D.shot(D.cam_look(room.player + Vector3(0, 1.3, 0), room.tom + Vector3.UP * 0.8), D.cam_look(room.player + Vector3(0.3, 1.25, -0.3), room.tom + Vector3.UP * 0.8), 14)
	await D.line("c_tape", "Phone")
	await D.wait(0.8)
	D.shot(D.cam_at(mia, 1.4, 0.4, 0.9, 0.9), D.cam_at(mia, 1.2, 0.3, 0.9, 0.9), 5)
	await D.line("c_mia1")
	D.shot(D.cam_at(tom, 1.2, -0.3, 1.0, 0.95), D.cam_at(tom, 1.0, -0.25, 1.0, 0.95), 8)
	await D.line("c_tom3")
	await D.line("c_mia2")
	D.shot(D.cam_at(jun, 1.5, 0.3), D.cam_at(jun, 1.4, 0.25), 5)
	await D.line("c_stay")
	await D.fade(1.0, 1.4)
	# outside, under the porch roof, in the rain
	game.indoor_dark(false)
	var out: Vector3 = ground(CLINIC_DOOR) + Vector3(0, 0, 4)
	put_player(out, yaw_to(out, CLINIC_DOOR))
	mia.place(out + Vector3(1.0, 0, 0.6), yaw_to(out, CLINIC_DOOR)); mia.force_anim = "Sit"
	e.place(out + Vector3(-1.5, 0, 1.0), P.rotation.y); rey.place(out + Vector3(2.2, 0, -0.5), P.rotation.y)
	tom.queue_free(); game.npcs.erase("TOM"); lamp.queue_free()
	jun.place(ground(CLINIC_DOOR) + Vector3(0, 0, -1.0), yaw_to(CLINIC_DOOR, out)); jun.visible = false
	D.shot(D.cam_look(out + Vector3(3.5, 1.4, 2.5), mia.global_position + Vector3.UP * 0.6), D.cam_look(out + Vector3(3.0, 1.4, 2.0), mia.global_position + Vector3.UP * 0.6), 12)
	await D.fade(0.0, 1.5)
	await D.wait(5.0)
	jun.visible = true; jun.walk_to(out + Vector3(0.4, 0, -1.2))
	await D.wait(2.5)
	D.shot(D.cam_at(jun, 1.5, 0.3), D.cam_at(jun, 1.3, 0.25), 8)
	await D.line("c_quiet")
	await D.wait(0.6)
	await D.line("c_join")
	D.cut_end()
	mia.force_anim = ""
	for who in ["ELI", "REY", "JUN", "MIA"]: game.npcs[who].mode = "follow"; game.npcs[who].face_to = null
	next("dusk")

## 10. DUSK: the harbor road
func s_dusk() -> void:
	game.set_time(18.4); game.set_rain(false); game.indoor_dark(false)
	for who in ["ELI", "REY", "JUN", "MIA"]:
		if not game.npcs.has(who) or game.npcs[who].mode != "follow": _companion(who)
	D.objective("East along Main Street", ground(Vector3(140, 0, 0)))
	zombie("ZA", Vector3(90, 0, 4), "idle"); zombie("ZD", Vector3(118, 0, -6), "feed"); zombie("ZB", Vector3(142, 0, 30), "idle")
	await D.reach(ground(Vector3(140, 0, 0)), 10.0)
	await D.line("k_hour")
	D.objective("The harbor road", ground(HARBOR_RD))
	await D.reach(ground(HARBOR_RD), 8.0)
	D.objective("")
	D.cut_begin()
	var mia: Node3D = game.npcs.MIA; var rey: Node3D = game.npcs.REY
	for who in ["ELI", "REY", "JUN", "MIA"]: game.npcs[who].mode = "script"
	var dir := (ground(Vector3(190, 0, 160)) - P.global_position).normalized()
	D.shot(D.cam_look(P.global_position + dir * 6 + Vector3(2, 1.7, 0), P.global_position + Vector3.UP * 1.2), D.cam_look(P.global_position + dir * 7 + Vector3(2.5, 2.2, 0), P.global_position + Vector3.UP * 1.0), 14)
	await D.line("k_aunt")
	await D.line("k_pier")
	await D.line("k_hold")
	for who in ["ELI", "REY", "JUN", "MIA"]: game.npcs[who].walk_to(ground(Vector3(190, 0, 160)) + Vector3(randf_range(-2, 2), 0, randf_range(-2, 2)))
	D.shot(D.cam_look(P.global_position + Vector3(-6, 3, -6), P.global_position + dir * 30), D.cam_look(P.global_position + Vector3(-8, 5, -8), P.global_position + dir * 40), 8)
	await D.wait(3.0)
	await D.fade(1.0, 2.0)
	await D.card("THE CORDON", "End of Part One · Day Six", 4.0)
	D.cut_end()
	for who in ["ELI", "REY", "JUN", "MIA"]: game.npcs[who].mode = "follow"
	await D.fade(0.0, 1.5)
	game.hud.toast("Part Two is coming. Greywater is yours to explore until then.")
	next("done")

func s_done() -> void:
	game.set_time(18.6)
	for who in ["ELI", "REY", "JUN", "MIA"]:
		if not game.npcs.has(who): _companion(who)
	D.objective("")
