extends CharacterBody3D
## A teammate as seen on this screen: their chosen survivor model, moved smoothly between network updates
## (drawn ~100 ms in the past, stamped with server time), animated from their speed and state, with a name tag,
## their gun in hand, muzzle flashes and positional gunfire. Zombies hosted here can target and hurt them.

var id := 0
var pname := "Survivor"
var look := "PM1"
var health := 100.0
var down := false
var dead := false
var snaps: Array = []          # [server_ms, pos, yaw, pitch]
var model: Node3D
var anim: AnimationPlayer
var tag: Label3D
var gun_slot: Node3D
var gun_idx := -1
var audio: AudioStreamPlayer3D
var flash: OmniLight3D
var cur_anim := ""
var vel := Vector3.ZERO
const DELAY := 110.0

func _ready() -> void:
	add_to_group("players"); add_to_group("remote_players")
	collision_layer = 2; collision_mask = 0
	var cs := CollisionShape3D.new(); var cap := CapsuleShape3D.new(); cap.radius = 0.34; cap.height = 1.8
	cs.shape = cap; cs.position.y = 0.9; add_child(cs)
	var ps: PackedScene = load("res://assets/models/people_%s.glb" % look)
	model = ps.instantiate(); add_child(model); model.rotation.y = PI
	anim = model.find_child("AnimationPlayer", true, false)
	for a in ["Idle", "Walk", "Run", "Aim", "Down"]:
		if anim and anim.has_animation(a): anim.get_animation(a).loop_mode = Animation.LOOP_LINEAR
	tag = Label3D.new(); tag.text = pname; tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED; tag.fixed_size = true; tag.pixel_size = 0.0012
	tag.font_size = 30; tag.outline_size = 8; tag.modulate = Color(0.85, 0.95, 1.0); tag.no_depth_test = true; tag.position.y = 2.15
	add_child(tag)
	for s in model.find_children("*", "Skeleton3D", true, false):
		var bone: int = (s as Skeleton3D).find_bone("Hand.R")
		if bone >= 0:
			var ba := BoneAttachment3D.new(); ba.bone_idx = bone; s.add_child(ba); gun_slot = Node3D.new(); ba.add_child(gun_slot)
		break
	audio = AudioStreamPlayer3D.new(); audio.unit_size = 25; audio.max_distance = 500; audio.max_polyphony = 4; add_child(audio)
	flash = OmniLight3D.new(); flash.light_color = Color(1, 0.7, 0.35); flash.omni_range = 8; flash.light_energy = 0; flash.position = Vector3(0, 1.4, -0.7); add_child(flash)

func push_state(d: Dictionary) -> void:
	var t: float = d.get("s", Net.server_ms())
	var p: Array = d.p
	snaps.append([t, Vector3(p[0], p[1], p[2]), float(d.y), float(d.get("pt", 0.0))])
	while snaps.size() > 30: snaps.pop_front()
	health = float(d.get("hp", 100)); down = bool(d.get("dn", false)); dead = bool(d.get("dd", false))
	var g := int(d.get("g", 0))
	if g != gun_idx: _set_gun(g)

func _set_gun(g: int) -> void:
	gun_idx = g
	if gun_slot == null: return
	for c in gun_slot.get_children(): c.queue_free()
	var srcs := ["wpn_real:R_m9", "wpn_real:R_akm", "wpn_real:R_r870"]
	var lens := [0.22, 0.82, 0.95]
	var wb = get_node_or_null("/root/Game/World")
	if wb == null or g < 0 or g >= srcs.size(): return
	var m: Node3D = wb.clone_of(srcs[g])
	if m == null: return
	var box: AABB = wb.aabb_of(m); var s: float = lens[g] / maxf(box.size.x, 0.01)
	m.scale = Vector3.ONE * s; m.position = -box.get_center() * s
	var holder := Node3D.new(); holder.add_child(m); holder.rotation = Vector3(0, PI / 2, PI / 2)
	gun_slot.add_child(holder)

func _process(dt: float) -> void:
	if snaps.is_empty(): return
	var t := Net.server_ms() - DELAY
	var a: Array = snaps[0]; var b: Array = snaps[snaps.size() - 1]
	var pos: Vector3; var yaw: float
	if t <= a[0]:
		pos = a[1]; yaw = a[2]
	elif t >= b[0]:
		# past the newest update: carry on along the last velocity for up to 250 ms
		var ex := clampf((t - b[0]) / 1000.0, 0, 0.25)
		pos = b[1] + vel * ex; yaw = b[2]
	else:
		for i in range(snaps.size() - 1, 0, -1):
			if snaps[i - 1][0] <= t:
				a = snaps[i - 1]; b = snaps[i]; break
		var k: float = (t - a[0]) / maxf(b[0] - a[0], 1.0)
		pos = (a[1] as Vector3).lerp(b[1], k); yaw = lerp_angle(a[2], b[2], k)
	if snaps.size() >= 2:
		var s1: Array = snaps[snaps.size() - 1]; var s0: Array = snaps[snaps.size() - 2]
		vel = (s1[1] - s0[1]) / maxf((s1[0] - s0[0]) / 1000.0, 0.001)
	var speed := Vector2(pos.x - global_position.x, pos.z - global_position.z).length() / maxf(dt, 0.001)
	global_position = pos; rotation.y = yaw
	var want := "Idle"
	if dead: want = "Down"
	elif down: want = "Down"
	elif speed > 4.5: want = "Run"
	elif speed > 0.4: want = "Walk"
	if want != cur_anim and anim and anim.has_animation(want):
		cur_anim = want; anim.play(want, 0.2)
	visible = not dead
	tag.text = pname + ("  ▼ DOWN" if down else "")
	tag.modulate = Color(1, 0.45, 0.4) if down else Color(0.85, 0.95, 1.0)
	flash.light_energy = maxf(flash.light_energy - dt * 80.0, 0)

func shot(d: Dictionary) -> void:
	var g := int(d.get("w", 0))
	audio.stream = load("res://assets/sfx/%s.wav" % ["pistol", "rifle", "shotgun"][clampi(g, 0, 2)]); audio.pitch_scale = randf_range(0.95, 1.05); audio.play()
	flash.light_energy = 5.0
	var game := get_node("/root/Game")
	var from := global_position + Vector3.UP * 1.45 - global_basis.z * 0.6
	for e in d.get("e", []):
		var end := Vector3(e[0], e[1], e[2])
		Fx.tracer(game.fx, from, end)
		if e.size() > 3:
			if int(e[3]) == 1: Fx.blood(game.fx, end, Vector3.UP, (end - from).normalized(), false)
			else: Fx.impact(game.fx, end, Vector3.UP, true)
	if Net.is_host(): game.noise(global_position, float(d.get("l", 60.0)))

func hurt(amount: float, from: Vector3) -> void:
	## Called by zombies simulated on this machine: tell that player they were hit.
	if down or dead: return
	Net.send_to(id, {"k": "pdmg", "n": amount, "f": [from.x, from.y, from.z]})
