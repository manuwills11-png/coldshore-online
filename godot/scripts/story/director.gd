extends Node
## Story director: everything a chapter script needs, as awaitable calls.
##   await line("e_name")            voiced line with subtitle (YOU lines use the player's own voice)
##   var c = await choose(["a", "b"]) dialogue choice on keys 1-3 (or click)
##   cut_begin() / cut_end()         letterbox, player frozen, zombies held, cinematic camera
##   shot(a, b, dur)                 move the cinematic camera from shot a to shot b
##   await fade(1.0, 0.8)            fade to black and back
##   await card("Title", "sub", 3)   title card
##   objective("Reach X", pos)       objective text + world marker; await reach(pos, r)
##   checkpoint("name")              autosave; death reloads the last one
##   await note("Title", "text")     a readable note or document

signal choice_made(i: int)
signal note_closed

var game: Node
var lines := {}
var look := "PM1"
var cine: Camera3D
var ui: CanvasLayer
var bar_top: ColorRect
var bar_bot: ColorRect
var black: ColorRect
var sub_lbl: RichTextLabel
var choice_box: VBoxContainer
var card_lbl: Label
var obj_lbl: Label
var marker: Label3D
var note_panel: PanelContainer
var note_lbl: RichTextLabel
var voice: AudioStreamPlayer
var in_cut := false
var _choices := []
var _choice_open := false
var obj_target = null          # Vector3 or Node3D
var obj_text := ""
var bark_q: Array = []
var bark_busy := false
var held_zombies: Array = []
var torch_was := 0.0
const NAMES := {"ELI": "Eli", "REY": "Reyes", "JUN": "June", "SAM": "Sam (voicemail)", "HART": "Col. Hart (radio)", "MIA": "Mia", "TOM": "Tom", "KES": "Lt. Kessler", "SOL": "Soldier", "DAR": "Dara", "GRD": "Union guard", "TEO": "Teo", "YOU": "You"}
const COLORS := {"ELI": "#f2c46b", "REY": "#9fc6e8", "JUN": "#9fe0c4", "SAM": "#d9b3ff", "HART": "#ff9a8a", "MIA": "#ffc2d8", "TOM": "#d8d0c0", "KES": "#ff8a7a", "SOL": "#c8c8c8", "DAR": "#f0a35e", "GRD": "#b8c8b0", "TEO": "#c9d98f", "YOU": "#ffffff"}

func _ready() -> void:
	lines = JSON.parse_string(FileAccess.get_file_as_string("res://story/lines.json"))
	_buses()
	cine = Camera3D.new(); cine.fov = 50; cine.near = 0.05; cine.far = 1600; add_child(cine)
	ui = CanvasLayer.new(); ui.layer = 5; add_child(ui)
	var root := Control.new(); root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT); root.mouse_filter = Control.MOUSE_FILTER_IGNORE; ui.add_child(root)
	bar_top = ColorRect.new(); bar_top.color = Color.BLACK; bar_top.anchor_right = 1; bar_top.offset_bottom = 0; root.add_child(bar_top)
	bar_bot = ColorRect.new(); bar_bot.color = Color.BLACK; bar_bot.anchor_right = 1; bar_bot.anchor_top = 1; bar_bot.anchor_bottom = 1; bar_bot.offset_top = 0; root.add_child(bar_bot)
	black = ColorRect.new(); black.color = Color(0, 0, 0, 0); black.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT); black.mouse_filter = Control.MOUSE_FILTER_IGNORE; root.add_child(black)
	sub_lbl = RichTextLabel.new(); sub_lbl.bbcode_enabled = true; sub_lbl.fit_content = true; sub_lbl.scroll_active = false
	sub_lbl.anchor_left = 0.18; sub_lbl.anchor_right = 0.82; sub_lbl.anchor_top = 1; sub_lbl.anchor_bottom = 1; sub_lbl.offset_top = -150; sub_lbl.offset_bottom = -70
	sub_lbl.add_theme_font_size_override("normal_font_size", 22); sub_lbl.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.9))
	sub_lbl.add_theme_constant_override("shadow_offset_x", 2); sub_lbl.add_theme_constant_override("shadow_offset_y", 2); sub_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(sub_lbl)
	choice_box = VBoxContainer.new(); choice_box.anchor_left = 0.3; choice_box.anchor_right = 0.7; choice_box.anchor_top = 1; choice_box.anchor_bottom = 1
	choice_box.offset_top = -260; choice_box.offset_bottom = -160; choice_box.alignment = BoxContainer.ALIGNMENT_END; root.add_child(choice_box)
	card_lbl = Label.new(); card_lbl.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT); card_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	card_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER; card_lbl.add_theme_font_size_override("font_size", 40); card_lbl.modulate.a = 0; root.add_child(card_lbl)
	obj_lbl = Label.new(); obj_lbl.position = Vector2(34, 92); obj_lbl.size = Vector2(700, 40); obj_lbl.add_theme_font_size_override("font_size", 18)
	obj_lbl.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.8)); obj_lbl.add_theme_constant_override("shadow_offset_x", 1); obj_lbl.add_theme_constant_override("shadow_offset_y", 1)
	root.add_child(obj_lbl)
	note_panel = PanelContainer.new(); note_panel.anchor_left = 0.3; note_panel.anchor_right = 0.7; note_panel.anchor_top = 0.18; note_panel.anchor_bottom = 0.82; note_panel.visible = false
	var sb := StyleBoxFlat.new(); sb.bg_color = Color(0.93, 0.9, 0.82); sb.set_content_margin_all(36); note_panel.add_theme_stylebox_override("panel", sb)
	note_lbl = RichTextLabel.new(); note_lbl.bbcode_enabled = true; note_lbl.add_theme_color_override("default_color", Color(0.15, 0.13, 0.1)); note_lbl.add_theme_font_size_override("normal_font_size", 19)
	note_panel.add_child(note_lbl); root.add_child(note_panel)
	marker = Label3D.new(); marker.text = "◆"; marker.billboard = BaseMaterial3D.BILLBOARD_ENABLED; marker.no_depth_test = true; marker.fixed_size = true
	marker.pixel_size = 0.0018; marker.font_size = 28; marker.outline_size = 6; marker.modulate = Color(1, 0.9, 0.6, 0.9); marker.visible = false; add_child(marker)
	voice = AudioStreamPlayer.new(); add_child(voice)

func _buses() -> void:
	# "Radio": narrow band, a little crunch. "Phone": narrow band.
	for nm in ["Radio", "Phone"]:
		if AudioServer.get_bus_index(nm) >= 0: continue
		AudioServer.add_bus(); var i := AudioServer.bus_count - 1; AudioServer.set_bus_name(i, nm)
		var hp := AudioEffectHighPassFilter.new(); hp.cutoff_hz = 450 if nm == "Radio" else 320; AudioServer.add_bus_effect(i, hp)
		var lp := AudioEffectLowPassFilter.new(); lp.cutoff_hz = 3000 if nm == "Radio" else 3400; AudioServer.add_bus_effect(i, lp)
		if nm == "Radio":
			var d := AudioEffectDistortion.new(); d.mode = AudioEffectDistortion.MODE_OVERDRIVE; d.drive = 0.35; AudioServer.add_bus_effect(i, d)

## ---------- speech
func _stream(id: String) -> AudioStream:
	var who: String = lines.get(id, {}).get("s", "")
	var fn := "res://assets/vo/%s_%s.mp3" % [id, look] if who == "YOU" else "res://assets/vo/%s.mp3" % id
	return load(fn) if ResourceLoader.exists(fn) else null

func line(id: String, bus := "Master", wait_extra := 0.25) -> void:
	var L: Dictionary = lines.get(id, {"s": "?", "t": id})
	var who: String = L.s
	sub_lbl.text = "[center][color=%s]%s[/color]   %s[/center]" % [COLORS.get(who, "#ffffff"), NAMES.get(who, who), L.t]
	sub_lbl.modulate.a = 1.0
	var st := _stream(id)
	var dur: float = 1.2 + String(L.t).length() * 0.055
	if st:
		voice.stream = st; voice.bus = bus; voice.play(); dur = st.get_length()
	var spk := _speaker_node(who)
	if spk: spk.talking = true
	if OS.get_environment("CS_SHOTLINE") != "": print("LINE ", id)
	if OS.get_environment("CS_SHOTLINE") == id: _shot_line(id)
	speaking += 1
	await get_tree().create_timer(dur + wait_extra).timeout
	speaking -= 1
	if spk: spk.talking = false
	if sub_lbl.text.contains(L.t): sub_lbl.modulate.a = 0.0

var speaking := 0
func _shot_line(id: String) -> void:
	## debug: photograph the screen shortly after a given line starts (CS_SHOTLINE=<line id>)
	await get_tree().create_timer(float(OS.get_environment("CS_SHOTLINE_DELAY")) if OS.get_environment("CS_SHOTLINE_DELAY") != "" else 1.0).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_jpg("user://line_%s.jpg" % id, 0.9)
	print("STORY line shot ", id)
	if OS.get_environment("CS_SHOTLINE_QUIT") != "": get_tree().quit()

func until_quiet() -> void:
	while speaking > 0: await get_tree().process_frame

func _speaker_node(who: String) -> Node:
	return game.npcs.get(who) if game and game.get("npcs") else null

func bark(id: String) -> void:
	## companion remarks during play: queued, never over a cutscene line
	if in_cut or bark_q.size() > 2: return
	bark_q.append(id)
	if not bark_busy: _bark_loop()

func _bark_loop() -> void:
	bark_busy = true
	while bark_q.size():
		var id: String = bark_q.pop_front()
		if in_cut: continue
		await line(id, "Master", 0.4)
	bark_busy = false

func choose(ids: Array) -> int:
	for c in choice_box.get_children(): c.queue_free()
	_choices = ids
	var i := 0
	for id in ids:
		var b := Button.new(); b.text = "%d.  %s" % [i + 1, lines.get(id, {}).get("t", id)]; b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.add_theme_font_size_override("font_size", 19); var k := i; b.pressed.connect(func(): _pick(k)); choice_box.add_child(b); i += 1
	_choice_open = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	var res: int = await choice_made
	for c in choice_box.get_children(): c.queue_free()
	if not in_cut: Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	await line(ids[res])
	return res

func _pick(i: int) -> void:
	if not _choice_open: return
	_choice_open = false; choice_made.emit(i)

func auto_choice(i: int) -> void:
	## used by the automated playthrough
	_pick(i)

func _unhandled_input(e: InputEvent) -> void:
	if _choice_open and e is InputEventKey and e.pressed and not e.echo:
		var n: int = e.keycode - KEY_1
		if n >= 0 and n < _choices.size(): _pick(n); get_viewport().set_input_as_handled()
	if note_panel.visible and ((e is InputEventKey and e.pressed and e.keycode in [KEY_E, KEY_ESCAPE, KEY_SPACE, KEY_ENTER]) or (e is InputEventMouseButton and e.pressed)):
		close_note(); get_viewport().set_input_as_handled()

## ---------- cutscenes
func cut_begin(hold_zombies := true) -> void:
	in_cut = true
	game.player.frozen = true
	torch_was = game.player.torch.light_energy; game.player.torch.light_energy = 0.0
	game.hud.visible = false
	sub_lbl.text = ""
	cine.global_transform = game.player.cam.global_transform; cine.fov = 55; cine.current = true
	var tw := create_tween().set_parallel(); tw.tween_property(bar_top, "offset_bottom", 90.0, 0.6); tw.tween_property(bar_bot, "offset_top", -90.0, 0.6)
	if hold_zombies:
		held_zombies = []
		for z in game.zombies:
			if is_instance_valid(z) and z.state != z.S.DEAD and not z.scripted: z.held = true; held_zombies.append(z)

func cut_end() -> void:
	in_cut = false
	game.player.frozen = false
	game.player.torch.light_energy = torch_was
	game.hud.visible = true
	sub_lbl.text = ""
	game.player.cam.current = true
	var tw := create_tween().set_parallel(); tw.tween_property(bar_top, "offset_bottom", 0.0, 0.5); tw.tween_property(bar_bot, "offset_top", 0.0, 0.5)
	for z in held_zombies:
		if is_instance_valid(z): z.held = false
	held_zombies = []
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func shot(a, b, dur: float, fov_a := 50.0, fov_b := 48.0) -> void:
	## a, b: Transform3D, or Callable returning one (re-evaluated every frame, so the camera can follow moving actors)
	var t := 0.0
	var my := Time.get_ticks_usec(); set_meta("shot", my)
	while t < dur and get_meta("shot") == my:
		var k := smoothstep(0.0, 1.0, t / dur)
		var ta: Transform3D = a.call() if a is Callable else a
		var tb: Transform3D = b.call() if b is Callable else b
		cine.global_transform = ta.interpolate_with(tb, k); cine.fov = lerpf(fov_a, fov_b, k)
		await get_tree().process_frame
		t += get_process_delta_time()

func cam_at(n: Node3D, dist := 1.6, side := 0.35, h := 1.6, look_h := 1.55) -> Transform3D:
	## a camera in front of a character, slightly to one side, looking at their face
	var fwd := -n.global_basis.z; var right := n.global_basis.x
	var pos := n.global_position + fwd * dist + right * side * dist + Vector3.UP * h
	return Transform3D(Basis.looking_at((n.global_position + Vector3.UP * look_h) - pos), pos)

func cam_look(pos: Vector3, at: Vector3) -> Transform3D:
	return Transform3D(Basis.looking_at(at - pos), pos)

func fade(to: float, dur: float) -> void:
	var tw := create_tween(); tw.tween_property(black, "color:a", to, dur)
	await tw.finished

func card(title: String, sub := "", dur := 3.0) -> void:
	card_lbl.text = title + ("\n" + sub if sub != "" else "")
	var tw := create_tween(); tw.tween_property(card_lbl, "modulate:a", 1.0, 0.8); tw.tween_interval(dur); tw.tween_property(card_lbl, "modulate:a", 0.0, 0.8)
	await tw.finished

func wait(s: float) -> void:
	await get_tree().create_timer(s).timeout

## ---------- objectives
func objective(text: String, target = null) -> void:
	obj_text = text; obj_target = target
	obj_lbl.text = text.to_upper() if text != "" else ""
	marker.visible = target != null
	game.hud.toast(text)

func reach(pos: Vector3, r := 4.0) -> void:
	while game.player.global_position.distance_to(pos) > r or game.player.dead:
		await get_tree().create_timer(0.2).timeout

func _process(_dt: float) -> void:
	if obj_target != null and marker.visible:
		var p: Vector3 = obj_target.global_position + Vector3.UP * 2.2 if obj_target is Node3D else obj_target + Vector3.UP * 1.8
		marker.global_position = p
		var d: float = game.player.global_position.distance_to(p)
		marker.text = "◆\n%d m" % int(d)
		marker.modulate.a = 0.0 if in_cut else clampf(0.35 + d / 60.0, 0.35, 0.9)

## ---------- notes
func note(title: String, body: String) -> void:
	note_lbl.text = "[b][font_size=24]%s[/font_size][/b]\n\n%s\n\n[i][font_size=14](E to close)[/font_size][/i]" % [title, body]
	note_panel.visible = true; game.player.frozen = true
	await note_closed

func close_note() -> void:
	note_panel.visible = false
	if not in_cut: game.player.frozen = false
	note_closed.emit()
