extends "res://scripts/story/day6.gd"
## THE CORDON, Part Two: "The Harbor". Runs straight on from Day Six with no level break: the Union gate at night,
## the walk in with Dara, a fuel run to Checkpoint Bravo in a hotwired pickup with the dead chasing the engine noise home,
## a quiet hour by the fire, the siege, and dawn on the pier. Same checkpoint/save as Part One.

const STEPS2 := ["gate", "union", "fuel", "fire", "siege", "morning", "done"]
const GATE := Vector3(250, 0, 4.2)
const GATE_OUT := Vector3(238, 0, 4.0)
const YARD_IN := Vector3(258, 0, 4.0)
const HALL := Vector3(270, 0, 48.5)
const FIRE := Vector3(268, 0, 32)
const GEN := Vector3(256, 0, 55.5)
const MEDTENT := Vector3(290, 0, -3.0)
const PICKUP := Vector3(141.66, 0, 26.94)
const BOWSER := Vector3(-262.5, 0, -6.5)
const PIER_END := Vector3(336, 2.85, 14)

var gate_panel: Node3D
var gate_body: CollisionShape3D
var harbor_lights: Array = []
var fire_light: OmniLight3D
var siren: AudioStreamPlayer
var cans := 0
var filling := false
var robot_on := false

func start(from_save: bool) -> void:
	game = get_parent(); W = game.world
	_build_gate(); _build_lights()
	super.start(from_save)

## ---------- harbor set dressing that the story switches on and off
func _build_gate() -> void:
	# two steel panels that slide along the wall line; closed unless the story opens them
	gate_panel = Node3D.new(); gate_panel.name = "UnionGate"; game.add_child(gate_panel)
	gate_panel.global_position = Vector3(GATE.x, 3.0, GATE.z)
	var m := StandardMaterial3D.new(); m.albedo_color = Color(0.22, 0.24, 0.23); m.metallic = 0.6; m.roughness = 0.55
	var rust := StandardMaterial3D.new(); rust.albedo_color = Color(0.36, 0.2, 0.1); rust.roughness = 0.9
	for i in 2:
		var mi := MeshInstance3D.new(); var bm := BoxMesh.new(); bm.size = Vector3(0.25, 3.2, 10.4); mi.mesh = bm; mi.material_override = m
		mi.position = Vector3(0, 1.6, -5.2 + i * 10.4); gate_panel.add_child(mi)
		for k in 4:   # cross braces and a rusty kick plate so it reads as a gate and not a wall
			var br := MeshInstance3D.new(); var bb := BoxMesh.new(); bb.size = Vector3(0.32, 0.18, 10.2); br.mesh = bb; br.material_override = rust if k == 0 else m
			br.position = Vector3(0, 0.2 + k * 0.95, 0); mi.add_child(br)
	var body := StaticBody3D.new(); gate_body = CollisionShape3D.new(); var bs := BoxShape3D.new(); bs.size = Vector3(0.5, 3.4, 20.8)
	gate_body.shape = bs; gate_body.position = Vector3(0, 1.7, 0); body.add_child(gate_body); gate_panel.add_child(body)

func gate_open(on: bool, instant := false) -> void:
	var p0 := gate_panel.get_child(0) as Node3D; var p1 := gate_panel.get_child(1) as Node3D
	var a := Vector3(0, 1.6, -5.2 - (10.0 if on else 0.0)); var b := Vector3(0, 1.6, 5.2 + (10.0 if on else 0.0))
	gate_body.disabled = on
	if instant:
		p0.position = a; p1.position = b; return
	var tw := create_tween().set_parallel(true)
	tw.tween_property(p0, "position", a, 2.2).set_trans(Tween.TRANS_SINE); tw.tween_property(p1, "position", b, 2.2).set_trans(Tween.TRANS_SINE)

func gate_break() -> void:
	# the dead push one panel off its runner: it leans in and the gap is open
	var p1 := gate_panel.get_child(1) as Node3D
	var tw := create_tween(); tw.tween_property(p1, "rotation", Vector3(0, 0, -0.5), 0.6).set_trans(Tween.TRANS_BOUNCE)
	tw.parallel().tween_property(p1, "position", Vector3(1.2, 0.8, 9.0), 0.6)
	(gate_body.shape as BoxShape3D).size = Vector3(0.5, 3.4, 10.0); gate_body.position = Vector3(0, 1.7, -5.2)
	var bang := AudioStreamPlayer3D.new(); bang.stream = load("res://assets/sfx/explosion.wav"); bang.unit_size = 30; bang.volume_db = -6
	game.add_child(bang); bang.global_position = gate_panel.global_position; bang.play(); bang.finished.connect(bang.queue_free)

func _build_lights() -> void:
	for p in [Vector3(262, 7.5, 14), Vector3(288, 7.5, 14), Vector3(262, 7.5, 46), Vector3(296, 7.5, 40), Vector3(252.5, 8, -8), Vector3(252.5, 8, 16.5)]:
		var l := SpotLight3D.new(); l.light_color = Color(1.0, 0.93, 0.8); l.light_energy = 9; l.spot_range = 38; l.spot_angle = 55
		l.shadow_enabled = harbor_lights.size() < 2
		game.add_child(l); l.global_position = p
		l.look_at(Vector3(276, 3, 26) if p.x > 255 else Vector3(236, 4, 4))
		harbor_lights.append(l)
	fire_light = OmniLight3D.new(); fire_light.light_color = Color(1, 0.55, 0.22); fire_light.light_energy = 0; fire_light.omni_range = 11; fire_light.shadow_enabled = true
	game.add_child(fire_light); fire_light.global_position = Vector3(FIRE.x, 3.8, FIRE.z)
	siren = AudioStreamPlayer.new(); siren.stream = load("res://assets/sfx/siren.wav"); siren.volume_db = -4; game.add_child(siren)
	var sw := siren.stream as AudioStreamWAV
	if sw: sw.loop_mode = AudioStreamWAV.LOOP_FORWARD; sw.loop_end = sw.data.size() / 2

func lights(on: bool) -> void:
	for l in harbor_lights: l.visible = on
	if W.harbor: W.harbor.set_beam(on)
	for l in get_tree().get_nodes_in_group("street_lights"):
		if l.global_position.x > 245 and l.global_position.x < 305 and l.global_position.z > -20 and l.global_position.z < 70: l.visible = on

func _process(dt: float) -> void:
	if fire_light and fire_light.light_energy > 0.0:
		fire_light.light_energy = 2.6 + sin(Time.get_ticks_msec() * 0.013) * 0.35 + randf() * 0.4

## ---------- people of the harbor
func union(who: String, mdl: String, armed := true) -> Node3D:
	var n := npc(who, mdl, armed)
	if who == "DAR": n.gun_dmg = 32.0; n.gun_rate = 0.9
	elif armed: n.gun_dmg = 26.0; n.gun_rate = 1.0; n.gun_sfx = "rifle" if who == "GRD1" else "pistol"
	return n

func dara() -> Node3D:
	return union("DAR", "PF2" if D.look == "PF1" else "PF1")

func _male(i: int) -> String:
	var opts := ["PM1", "PM2", "DIAZ"].filter(func(m): return m != D.look)
	return opts[i % opts.size()]

func party(who_list: Array) -> void:
	for who in who_list:
		if not game.npcs.has(who) or game.npcs[who].mode != "follow": _companion(who)
		game.npcs[who].visible = true

func drop(who: String) -> void:
	if game.npcs.has(who): game.npcs[who].queue_free(); game.npcs.erase(who)

func s_done() -> void:
	# a save from before Part Two existed ends at the harbor road: carry straight on
	if not flag("p2_done"):
		next("gate"); return
	game.set_time(9.0); game.set_rain(false); lights(false); gate_open(true, true)
	var d := dara(); d.mode = "script"; d.place(ground(Vector3(296, 0, 16)), PI / 2)
	party(["ELI", "REY", "JUN"])
	D.objective("")
	game.hud.toast("Part Three is coming. The county is yours to explore until then.")

## =====================================================================================
## 11. THE UNION GATE (night)
func s_gate() -> void:
	game.set_time(21.2); game.set_rain(false); lights(true); gate_open(false, true); game.indoor_dark(false)
	party(["ELI", "REY", "JUN", "MIA"])
	if P.global_position.distance_to(ground(HARBOR_RD)) > 50 and P.global_position.x < 150:
		put_player(ground(HARBOR_RD), yaw_to(HARBOR_RD, GATE))
	await D.fade(0.0, 1.2)
	await D.card("THE CORDON", "Part Two · The Harbor", 3.0)
	zombie("ZA", Vector3(196, 0, 2), "idle", false, 1.0); zombie("ZC", Vector3(204, 0, -4), "feed"); zombie("ZB", Vector3(214, 0, 8), "idle", false, 2.5)
	D.objective("The Union gate, end of Main Street", ground(GATE_OUT))
	await D.wait(2.0)
	D.bark("k_hour")
	await D.reach(ground(GATE_OUT), 38.0)
	D.bark("h_lights")
	await D.reach(ground(GATE_OUT), 9.0)
	while game.alive_near(P.global_position, 30.0) > 0: await D.wait(0.5)
	D.objective("")
	var d := dara(); d.mode = "script"; d.visible = false; d.place(ground(YARD_IN) + Vector3(2, 0, 0), yaw_to(YARD_IN, GATE_OUT))
	D.cut_begin()
	for who in ["ELI", "REY", "JUN", "MIA"]: game.npcs[who].mode = "script"
	put_player(GATE_OUT, yaw_to(GATE_OUT, GATE))
	var e: Node3D = game.npcs.ELI; var rey: Node3D = game.npcs.REY; var jun: Node3D = game.npcs.JUN; var mia: Node3D = game.npcs.MIA
	e.place(ground(GATE_OUT + Vector3(-1.8, 0, 1.6)), P.rotation.y); rey.place(ground(GATE_OUT + Vector3(-0.6, 0, -1.8)), P.rotation.y)
	jun.place(ground(GATE_OUT + Vector3(-2.4, 0, -0.6)), P.rotation.y); mia.place(ground(GATE_OUT + Vector3(-2.8, 0, 0.4)), P.rotation.y)
	var tower := Vector3(252, 9.5, -8.2)
	D.shot(D.cam_look(ground(GATE_OUT) + Vector3(-7, 1.4, 5), tower), D.cam_look(ground(GATE_OUT) + Vector3(-6, 1.3, 4), tower + Vector3(0, -2, 0)), 6)
	await D.line("h_grd1")
	await D.line("h_grd2")
	await D.wait(1.0)
	gate_open(true)
	d.visible = true; d.place(ground(YARD_IN), yaw_to(YARD_IN, GATE_OUT)); d.walk_to(ground(GATE + Vector3(-3.5, 0, 0)))
	D.shot(D.cam_look(ground(GATE_OUT) + Vector3(1.0, 1.6, -1.2), ground(GATE) + Vector3(0, 1.5, 0)), D.cam_look(ground(GATE_OUT) + Vector3(1.6, 1.6, -1.0), ground(GATE) + Vector3(-2, 1.6, 0)), 4)
	await D.wait(3.0)
	d.face_to = rey.global_position
	D.shot(D.cam_at(d, 1.8, 0.4), D.cam_at(d, 1.5, 0.3), 9)
	await D.line("h_dar1")
	D.shot(D.cam_at(rey, 1.6, -0.4), D.cam_at(rey, 1.4, -0.3), 5)
	await D.line("h_rey1")
	mia.walk_to(d.global_position + (rey.global_position - d.global_position).normalized() * 1.2)
	D.shot(D.cam_at(mia, 1.5, 0.5, 1.1, 1.0), D.cam_at(mia, 1.3, 0.4, 1.1, 1.0), 4)
	await D.line("h_mia1")
	d.face_to = mia.global_position; d.force_anim = "Heal"
	D.shot(D.cam_at(d, 1.4, -0.5, 1.3, 1.2), D.cam_at(d, 1.2, -0.4, 1.3, 1.2), 7)
	await D.line("h_dar2")
	D.shot(D.cam_at(jun, 1.5, 0.3), D.cam_at(jun, 1.4, 0.25), 7)
	await D.line("h_jun1")
	var c: int = await D.choose(["h_c_prom", "h_c_ask"])
	D.shot(D.cam_at(d, 1.3, 0.2, 1.3, 1.25), D.cam_at(d, 1.15, 0.15, 1.3, 1.25), 8)
	await D.wait(1.6)
	await D.line("h_dar3")
	d.force_anim = ""
	D.cut_end()
	d.face_to = null
	for who in ["ELI", "REY", "JUN", "MIA"]: game.npcs[who].mode = "follow"
	flag("gate_choice", c)
	next("union")

## 12. WALK AND TALK WITH DARA
func s_union() -> void:
	game.set_time(21.4); lights(true); gate_open(false, true)
	party(["ELI", "REY", "JUN", "MIA"])
	var d := dara(); d.mode = "script"; d.force_anim = ""
	if P.global_position.distance_to(ground(GATE)) > 30: put_player(ground(YARD_IN), PI)
	else: put_player(ground(YARD_IN), yaw_to(YARD_IN, HALL))
	d.place(ground(YARD_IN) + Vector3(1.5, 0, 1.0), yaw_to(YARD_IN, HALL))
	var mia: Node3D = game.npcs.MIA; mia.mode = "script"; mia.walk_to(ground(MEDTENT)); flag("mia_tent", true)
	D.objective("Walk with Dara", d)
	# she walks the yard at an easy pace and talks; you keep up or you don't
	d.walk_to(ground(Vector3(268, 0, 14)))
	await D.wait(1.0)
	await D.line("h_walk1")
	await d.arrive()
	d.walk_to(ground(Vector3(270, 0, 38)))
	await D.line("h_walk2")
	D.bark("h_eli_wall")
	await d.arrive()
	d.walk_to(ground(HALL))
	await d.arrive()
	await D.reach(ground(HALL), 6.0)
	D.objective("")
	D.cut_begin()
	var rey: Node3D = game.npcs.REY; var e: Node3D = game.npcs.ELI; var jun: Node3D = game.npcs.JUN
	for n in [rey, e, jun]: n.mode = "script"
	put_player(ground(HALL) + Vector3(0, 0, -2.4), 0.0)
	d.place(ground(HALL), PI); d.face_to = P.global_position
	rey.place(ground(HALL) + Vector3(2.0, 0, -2.0), yaw_to(HALL + Vector3(2, 0, -2), HALL)); e.place(ground(HALL) + Vector3(-2.0, 0, -1.6), yaw_to(HALL + Vector3(-2, 0, -1.6), HALL))
	jun.place(ground(HALL) + Vector3(-1.0, 0, -3.6), yaw_to(HALL + Vector3(-1, 0, -3.6), HALL))
	D.shot(D.cam_at(d, 1.7, 0.4), D.cam_at(d, 1.45, 0.3), 12)
	await D.line("h_sam1")
	var c: int = await D.choose(["h_c_where", "h_c_trust"])
	await D.line("h_r_where" if c == 0 else "h_r_trust")
	D.shot(D.cam_look(ground(HALL) + Vector3(5, 2.2, -6), Vector3(322, 12, -24)), D.cam_look(ground(HALL) + Vector3(6, 2.4, -7), Vector3(322, 16, -24)), 10)
	await D.line("h_air")
	D.shot(D.cam_at(d, 1.5, -0.35), D.cam_at(d, 1.35, -0.3), 13)
	await D.line("h_kcld")
	await D.line("h_tank")
	D.shot(D.cam_at(rey, 1.5, 0.3), D.cam_at(rey, 1.35, 0.25), 5)
	await D.line("h_bowser")
	D.shot(D.cam_at(e, 1.5, -0.3), D.cam_at(e, 1.35, -0.25), 5)
	await D.line("h_truck")
	D.shot(D.cam_at(d, 1.4, 0.3), D.cam_at(d, 1.3, 0.25), 4)
	await D.line("h_loud")
	D.shot(D.cam_at(jun, 1.5, 0.3), D.cam_at(jun, 1.35, 0.25), 5)
	await D.line("h_stay")
	D.cut_end()
	d.face_to = null
	for n in [rey, e]: n.mode = "follow"
	jun.mode = "script"; jun.walk_to(ground(MEDTENT + Vector3(-1.5, 0, 1.5)))
	next("fuel")

## 13. THE FUEL RUN
func s_fuel() -> void:
	game.set_time(21.8); game.set_rain(false); lights(true)
	party(["ELI", "REY"])
	for who in ["JUN", "MIA"]:
		var n := npc(who, "MIA" if who == "MIA" else "", who != "MIA"); n.mode = "script"; n.visible = true
		n.place(ground(MEDTENT + (Vector3(-1.5, 0, 1.5) if who == "JUN" else Vector3(0.5, 0, 0.5))), 0.0)
		if who == "MIA": n.force_anim = "Sit"
	var d := dara(); d.mode = "script"; d.place(ground(GATE + Vector3(6, 0, -3)), PI / 2)
	if P.global_position.distance_to(ground(PICKUP)) > 140: put_player(ground(YARD_IN), PI / 2)
	# the gate opens for the run out
	gate_open(true)
	var truck := _find_car(PICKUP, 6.0)
	D.objective("The pickup on Main Street. Hold E to hotwire", ground(PICKUP))
	zombie("ZB", Vector3(170, 0, 10), "idle", false, 0.7); zombie("ZD", Vector3(160, 0, 34), "feed")
	while game.driving == null:
		await D.wait(0.3)
		if P.dead: return
	gate_open(false)
	D.bark("f_drive")
	D.objective("Checkpoint Bravo", ground(BRAVO))
	# a few on the road to plough through
	for x in [80.0, 20.0, -40.0, -120.0, -180.0]:
		zombie(["ZA", "ZB", "ZC"][randi() % 3], Vector3(x, 0, randf_range(-3, 3)), "idle", false, randf() * TAU)
	await D.reach(ground(BRAVO + Vector3(10, 0, 0)), 22.0)
	D.bark("f_lot")
	D.objective("Get out at the generator", ground(BOWSER))
	while game.driving != null:
		await D.wait(0.3)
		if P.dead: return
	cans = 0
	D.objective("Fill the jerrycans (0/3)", ground(BOWSER))
	var spawns := [Vector3(-330, 0, 10), Vector3(-300, 0, -40), Vector3(-310, 0, 40), Vector3(-200, 0, -30), Vector3(-280, 0, 50)]
	for i in 3:
		var p := ground(BOWSER + Vector3(i * 1.1, 0, 0.3 * i)) + Vector3.UP * 0.4
		game.add_pickup(p, "Hold still   Fill a jerrycan", func(): _fill())
	var wave := 0
	while cans < 3:
		await D.wait(0.5)
		if P.dead: return
		if filling and wave < 6 and randf() < 0.35:
			for k in 2 + wave / 2:
				zombie(["ZA", "ZB", "ZC", "ZD"][randi() % 4], spawns[(wave + k) % spawns.size()] + Vector3(randf_range(-5, 5), 0, randf_range(-5, 5)), "chase", wave >= 2 and k == 0)
			if wave == 0: D.bark("f_pump")
			if wave == 3: D.bark("f_more")
			wave += 1
	D.bark("f_go")
	flag("fuel", true)
	# the herd that heard the pump comes down the highway after you
	for k in 14:
		zombie(["ZA", "ZB", "ZC", "ZD"][k % 4], Vector3(-320 + randf_range(-20, 20), 0, randf_range(-30, 30)), "chase", k % 3 == 0)
	for x in [-90.0, -10.0, 60.0, 120.0, 180.0, 205.0]:
		for k in 2: zombie(["ZA", "ZB", "ZC"][randi() % 3], Vector3(x + randf_range(-4, 4), 0, randf_range(-3, 3)), "idle", false, randf() * TAU)
	D.objective("Back to the truck", _nearest_vehicle())
	while game.driving == null:
		await D.wait(0.3)
		if P.dead: return
		var v := _nearest_vehicle()
		if v == null:     # truck's gone: it's a run
			D.objective("Run for the harbor", ground(GATE_OUT)); break
	D.bark("f_ram")
	D.objective("Get back to the harbor", ground(GATE_OUT))
	await D.reach(ground(GATE_OUT + Vector3(-25, 0, 0)), 18.0)
	D.bark("f_gate")
	gate_open(true)
	D.objective("Inside the walls", ground(YARD_IN + Vector3(6, 0, 0)))
	await D.reach(ground(YARD_IN + Vector3(6, 0, 0)), 9.0)
	gate_open(false)
	if game.driving:
		game.driving.linear_velocity = Vector3.ZERO; game.driving.angular_velocity = Vector3.ZERO; game.exit_vehicle()
	D.objective("")
	D.cut_begin()
	for z in game.zombies:
		if is_instance_valid(z) and z.global_position.x > 251: z.queue_free()
	put_player(ground(YARD_IN + Vector3(6, 0, 2)), yaw_to(YARD_IN, GATE))
	d.place(ground(YARD_IN + Vector3(9, 0, -1)), yaw_to(YARD_IN + Vector3(9, 0, -1), P.global_position)); d.face_to = P.global_position
	D.shot(D.cam_look(ground(YARD_IN) + Vector3(4, 1.6, -4), ground(GATE) + Vector3(-1, 1.8, 0)), D.cam_look(ground(YARD_IN) + Vector3(3, 1.7, -4.5), ground(GATE) + Vector3(-3, 2.2, 0)), 5)
	await D.wait(2.5)
	D.shot(D.cam_at(d, 1.6, 0.35), D.cam_at(d, 1.4, 0.3), 12)
	await D.line("f_back")
	await D.fade(1.0, 1.5)
	D.cut_end()
	clear_zombies()
	d.face_to = null
	next("fire")

func _fill() -> void:
	filling = true; P.frozen = true
	var t := 0.0
	while t < 2.4:
		game.hud.timer_text = "FILLING  %d%%" % int(t / 2.4 * 100)
		game.noise(P.global_position, 45.0)
		await D.wait(0.2); t += 0.2
		if P.dead: break
	game.hud.timer_text = ""
	P.frozen = false; filling = false
	cans += 1
	D.objective("Fill the jerrycans (%d/3)" % cans, ground(BOWSER) if cans < 3 else null)

func _find_car(at: Vector3, r: float) -> Node3D:
	for c in get_tree().get_nodes_in_group("cars") + get_tree().get_nodes_in_group("vehicles"):
		if is_instance_valid(c) and Vector2(c.global_position.x - at.x, c.global_position.z - at.z).length() < r: return c
	return null

func _nearest_vehicle() -> Node3D:
	var best: Node3D = null; var bd := 400.0
	for c in get_tree().get_nodes_in_group("vehicles"):
		if is_instance_valid(c) and c.hp > 0:
			var dd: float = c.global_position.distance_to(P.global_position)
			if dd < bd: bd = dd; best = c
	return best

## 14. THE FIRE
func s_fire() -> void:
	game.set_time(23.2); game.set_rain(false); lights(true); gate_open(false, true)
	fire_light.light_energy = 2.6
	for z in game.zombies:
		if is_instance_valid(z): z.queue_free()
	game.zombies.clear()
	var d := dara(); d.mode = "script"; d.place(PIER_END, PI / 2); d.force_anim = ""
	var e := npc("ELI"); e.mode = "script"; e.place(ground(Vector3(264, 0, 36.2)), yaw_to(Vector3(264, 0, 36.2), FIRE)); e.force_anim = "Sit"
	var rey := npc("REY"); rey.mode = "script"; rey.place(ground(Vector3(271.5, 0, 28.4)), yaw_to(Vector3(271.5, 0, 28.4), FIRE)); rey.force_anim = ""
	var jun := npc("JUN"); jun.mode = "script"; jun.place(ground(Vector3(265.2, 0, 29.0)), yaw_to(Vector3(265.2, 0, 29.0), FIRE))
	var mia := npc("MIA", "MIA", false); mia.visible = false
	var teo := union("TEO", _male(0)); teo.mode = "script"; teo.place(ground(Vector3(256, 0, 9)), yaw_to(Vector3(256, 0, 9), FIRE))
	put_player(ground(FIRE + Vector3(2.5, 0, 2.5)), yaw_to(FIRE + Vector3(2.5, 0, 2.5), FIRE))
	await D.fade(0.0, 2.0)
	game.talk_lines = {"ELI": ["n_eli", "n_find"], "REY": ["n_rey", "n_rey2"], "JUN": ["n_jun"], "TEO": ["n_teo"]}
	game.talk_i = {}
	D.objective("Rest. When you're ready, find Dara on the pier", PIER_END)
	await D.reach(PIER_END, 3.2)
	D.objective("")
	D.cut_begin()
	var sit := PIER_END + Vector3(-1.4, 0, 0.9)
	put_player(sit, yaw_to(sit, PIER_END + Vector3(10, 0, 0)))
	d.place(PIER_END, yaw_to(PIER_END, PIER_END + Vector3(10, 0, -2)))
	var lh := Vector3(322, 18, -24)
	D.shot(D.cam_look(PIER_END + Vector3(-5, 1.8, 4), PIER_END + Vector3(4, 1.0, -2)), D.cam_look(PIER_END + Vector3(-4.5, 1.9, 3.5), lh), 9)
	await D.line("n_dar1")
	d.face_to = P.global_position
	var c: int = await D.choose(["n_c_sing", "n_c_tom"])
	D.shot(D.cam_at(d, 1.5, 0.35, 1.6, 1.5), D.cam_at(d, 1.3, 0.3, 1.6, 1.5), 12)
	await D.line("n_r_sing" if c == 0 else "n_r_tom")
	await D.wait(0.8)
	D.shot(D.cam_at(d, 1.2, -0.3, 1.6, 1.55), D.cam_at(d, 1.1, -0.25, 1.6, 1.55), 6)
	await D.line("n_dar2")
	await D.wait(1.2)
	siren.play()
	D.shot(D.cam_look(PIER_END + Vector3(2, 1.6, 3), Vector3(270, 6, 66)), D.cam_look(PIER_END + Vector3(1, 1.7, 2.5), Vector3(262, 5, 66)), 6)
	await D.line("n_siren", "Radio")
	await D.line("n_all")
	D.cut_end()
	d.face_to = null; game.talk_lines = {}
	flag("pier_talk", c)
	next("siege")

## 15. THE SIEGE
func s_siege() -> void:
	game.set_time(0.4); game.set_rain(true); lights(true); gate_open(false, true)
	fire_light.light_energy = 2.6
	if not siren.playing: siren.play()
	clear_zombies()
	party(["ELI", "REY", "JUN"])
	for who in ["ELI", "REY", "JUN"]: game.npcs[who].force_anim = ""
	drop("MIA")
	var d := dara(); d.mode = "hold"; d.place(ground(Vector3(262, 0, 8)), -PI / 2); d.force_anim = ""
	var teo := union("TEO", _male(0)); teo.mode = "hold"; teo.place(ground(Vector3(266, 0, 54)), 0.0)
	var g1 := union("GRD1", _male(1)); g1.mode = "hold"; g1.place(ground(Vector3(258, 0, -1)), -PI / 2)
	var g2 := union("GRD2", _male(2)); g2.mode = "hold"; g2.place(ground(Vector3(284, 0, 52)), 0.0)
	if P.global_position.distance_to(ground(FIRE)) > 60: put_player(ground(FIRE + Vector3(-4, 0, -6)), -PI / 2)
	D.objective("Hold the harbor", null)
	await D.wait(2.0)
	D.bark("s_thin")
	var t := 0.0; var wave := 0; var broke := false; var dark := false
	var north := func(k: int) -> Vector3: return Vector3(randf_range(256, 296), 3.6, randf_range(60.5, 63.0))
	var west := [Vector3(205, 0, 4), Vector3(215, 0, -20), Vector3(212, 0, 30), Vector3(190, 0, 8)]
	while t < 75.0:
		if t >= wave * 8.0 and wave < 9:
			# over the north wall: they come down off the pallets inside the yard
			for k in 2 + wave / 3:
				zombie(["ZA", "ZB", "ZC", "ZD"][randi() % 4], north.call(k), "chase", wave >= 4 and k == 0)
			if broke:
				for k in 3 + wave / 2:
					zombie(["ZA", "ZB", "ZC", "ZD"][randi() % 4], west[(wave + k) % west.size()] + Vector3(randf_range(-5, 5), 0, randf_range(-5, 5)), "chase", k == 0)
			wave += 1
		if t >= 16.0 and not broke:
			broke = true; gate_break(); D.bark("s_gate")
			for k in 6: zombie(["ZA", "ZB", "ZC"][k % 3], Vector3(244, 0, randf_range(-4, 12)), "chase", k < 2)
		if t >= 34.0 and not dark:
			dark = true
			lights(false); fire_light.light_energy = 0.0
			await D.line("s_dark")
			D.bark("s_gen")
			await _generator()
			lights(true); fire_light.light_energy = 2.6
			D.bark("s_lit")
			D.objective("Hold the harbor", null)
		game.hud.timer_text = "HOLD THE HARBOR  %d" % int(ceil(75.0 - t))
		await D.wait(0.25); t += 0.25
		if P.dead: return
	game.hud.timer_text = ""
	siren.stop()
	D.objective("Finish the ones inside the walls")
	while game.alive_near(ground(Vector3(275, 0, 25)), 55.0) > 0:
		await D.wait(0.4)
		if P.dead: return
	D.objective("")
	D.bark("s_last")
	await D.until_quiet()
	await D.wait(1.0)
	# Teo
	D.cut_begin()
	for z in game.zombies:
		if is_instance_valid(z) and z.state != z.S.DEAD: z.queue_free()
	var tp := ground(Vector3(268, 0, 58))
	teo.mode = "script"; teo.place(tp, PI / 2); teo.force_anim = "Down"; teo.down = false
	d.mode = "script"; d.place(tp + Vector3(1.0, 0, 0.4), yaw_to(tp + Vector3(1, 0, 0.4), tp)); d.force_anim = "Heal"
	put_player(tp + Vector3(-2.2, 0, -2.0), yaw_to(tp + Vector3(-2.2, 0, -2), tp))
	D.shot(D.cam_look(tp + Vector3(-1.4, 0.9, -1.2), tp + Vector3(0, 0.5, 0)), D.cam_look(tp + Vector3(-1.1, 0.8, -1.0), tp + Vector3(0, 0.45, 0)), 8)
	await D.line("s_teo")
	D.shot(D.cam_at(d, 1.2, 0.3, 1.0, 0.95), D.cam_at(d, 1.0, 0.25, 1.0, 0.95), 7)
	await D.line("s_teo2")
	await D.wait(1.0)
	await D.fade(1.0, 0.25)
	d._fire_at_point(tp + Vector3(0, 0.3, 0))
	await D.wait(2.5)
	drop("TEO"); drop("GRD1"); drop("GRD2")
	D.cut_end()
	flag("teo_dead", true)
	next("morning")

func _generator() -> void:
	D.objective("Restart the generator", ground(GEN))
	var done := [false]
	game.add_interact(ground(GEN) + Vector3.UP * 0.9, "Hold still   Prime the fuel line", func():
		P.frozen = true
		var t := 0.0
		while t < 3.0:
			game.hud.timer_text = "PRIMING  %d%%" % int(t / 3.0 * 100)
			await D.wait(0.2); t += 0.2
			if P.dead: break
		game.hud.timer_text = ""; P.frozen = false; done[0] = true)
	while not done[0]:
		await D.wait(0.3)
		if P.dead: return

## 16. DAWN ON THE PIER
func s_morning() -> void:
	game.set_time(6.3); game.set_rain(false); lights(false); gate_open(false, true); fire_light.light_energy = 0.0
	clear_zombies(); siren.stop()
	for k in ["TEO", "GRD1", "GRD2"]: drop(k)
	party(["ELI", "REY", "JUN"])
	await D.fade(1.0, 0.01)
	var d := dara(); d.mode = "script"; d.force_anim = ""
	var rey: Node3D = game.npcs.REY; var e: Node3D = game.npcs.ELI; var jun: Node3D = game.npcs.JUN
	var mia := npc("MIA", "MIA", false); mia.visible = true; mia.mode = "script"; mia.force_anim = ""
	var p0 := Vector3(318, 2.85, 14)
	put_player(p0, yaw_to(p0, PIER_END + Vector3(10, 0, 0)))
	d.place(p0 + Vector3(2.0, 0, -0.9), yaw_to(p0 + Vector3(2, 0, -0.9), p0 + Vector3(12, 0, 0)))
	for n in [rey, e, jun]: n.mode = "script"
	rey.place(p0 + Vector3(-2.2, 0, 1.0), yaw_to(p0 + Vector3(-2.2, 0, 1), p0 + Vector3(2, 0, -0.9)))
	e.place(Vector3(306, 2.85, 13.2), PI / 2); jun.place(Vector3(305, 2.85, 14.8), PI / 2); mia.place(Vector3(307.5, 2.85, 14.6), PI / 2)
	D.cut_begin()
	D.shot(D.cam_look(p0 + Vector3(-6, 3, 6), PIER_END + Vector3(20, 1, -6)), D.cam_look(p0 + Vector3(-5, 2.4, 5), p0 + Vector3(2, 1.5, -0.9)), 10)
	await D.fade(0.0, 2.5)
	await D.line("w_cost")
	d.face_to = rey.global_position; rey.face_to = d.global_position
	D.shot(D.cam_at(d, 1.6, 0.4), D.cam_at(d, 1.4, 0.3), 6)
	await D.line("w_dar")
	D.shot(D.cam_at(rey, 1.6, -0.4), D.cam_at(rey, 1.4, -0.3), 4)
	await D.line("w_rey")
	await D.wait(1.0)
	D.shot(D.cam_at(d, 1.4, 0.3), D.cam_at(d, 1.3, 0.25), 3)
	await D.line("w_dar2")
	d.face_to = PIER_END + Vector3(20, 0, 0)
	D.shot(D.cam_look(p0 + Vector3(3, 1.7, 3), PIER_END + Vector3(30, 1, -10)), D.cam_look(p0 + Vector3(3.5, 1.8, 2.5), PIER_END + Vector3(30, 3, -14)), 6)
	await D.line("w_tide")
	mia.walk_to(p0 + Vector3(-0.6, 0, 1.4))
	await D.wait(2.5)
	mia.face_to = P.global_position
	D.shot(D.cam_at(mia, 1.4, 0.4, 0.95, 0.9), D.cam_at(mia, 1.2, 0.3, 0.95, 0.9), 7)
	await D.line("w_mia")
	var c: int = await D.choose(["w_c_yes", "w_c_try"])
	flag("told_mia", c)
	d.face_to = P.global_position
	D.shot(D.cam_at(d, 1.3, -0.3, 1.6, 1.55), D.cam_at(d, 1.15, -0.25, 1.6, 1.55), 9)
	await D.line("w_bye")
	await D.line("w_go")
	await D.line("w_truth")
	D.shot(D.cam_look(p0 + Vector3(-4, 2.0, -5), Vector3(322, 14, -24)), D.cam_look(p0 + Vector3(-8, 5, -8), Vector3(322, 18, -24)), 9)
	await D.wait(3.5)
	await D.fade(1.0, 2.0)
	await D.card("THE CORDON", "End of Part Two · The Harbor", 4.0)
	flag("p2_done", true)
	D.cut_end()
	for n in [rey, e, jun]: n.mode = "follow"; n.face_to = null
	mia.mode = "script"; d.face_to = null
	await D.fade(0.0, 1.5)
	next("done")

## ---------- the test robot drives and fills cans for itself (game._run_story_test calls this every quarter second)
func robot() -> void:
	var st: String = save.step
	if D.in_cut: return
	if st == "fuel" or (st == "siege" and D.obj_text.begins_with("Restart")):
		for it in game.interacts.duplicate():
			if D.obj_target != null and it.pos.distance_to(D.obj_target if D.obj_target is Vector3 else D.obj_target.global_position) < 4.0 and not P.frozen:
				P.global_position = it.pos - Vector3.UP * 0.9 + Vector3(0.8, 0, 0); game.interacts.erase(it); it.cb.call(); return
	if st != "fuel": return
	var obj: String = D.obj_text
	if obj.begins_with("The pickup") and game.driving == null:
		var c := _find_car(PICKUP, 6.0)
		if c and P.global_position.distance_to(c.global_position) < 8.0:
			var v = game.make_vehicle(c) if c.is_in_group("cars") else c
			await get_tree().physics_frame
			game.enter_vehicle(v)
	elif (obj.begins_with("Back to the truck")) and game.driving == null:
		var v := _nearest_vehicle()
		if v: P.global_position = v.global_position + Vector3(2.5, 0, 0); game.enter_vehicle(v)
	elif obj.begins_with("Get out") and game.driving != null and P.global_position.distance_to(ground(BOWSER)) < 30.0:
		game.driving.linear_velocity = Vector3.ZERO; game.exit_vehicle()
	elif game.driving != null and D.obj_target != null:
		# warp the truck along the objective like the walking robot does
		var v: Node3D = game.driving
		var tp: Vector3 = D.obj_target if D.obj_target is Vector3 else D.obj_target.global_position
		var dd := v.global_position.distance_to(tp)
		if dd > 6.0:
			var np := v.global_position + (tp - v.global_position).normalized() * minf(14.0, dd - 4.0)
			np.y = W.height_at(np.x, np.z) + 0.6
			v.global_position = np; v.linear_velocity = Vector3.ZERO
			v.rotation.y = yaw_to(np, tp)
