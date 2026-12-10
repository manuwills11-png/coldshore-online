extends Control
## HUD: health and stamina, gun and ammo, dynamic crosshair with hit markers, objective, damage vignette, toasts, death screen.

var game: Node
var ammo_lbl: Label
var gun_lbl: Label
var obj_lbl: Label
var toast_lbl: Label
var help_lbl: Label
var death: Control
var vignette: ColorRect
var toast_t := 0.0
var objective_mode := false     # story: no kill counter, the director shows the objective
var prompt := ""
var timer_text := ""

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT); mouse_filter = Control.MOUSE_FILTER_IGNORE
	vignette = ColorRect.new(); vignette.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT); vignette.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sm := ShaderMaterial.new(); sm.shader = load("res://shaders/vignette.gdshader"); vignette.material = sm; add_child(vignette)
	ammo_lbl = _label(46, HORIZONTAL_ALIGNMENT_RIGHT); _corner(ammo_lbl, 1, 1, Rect2(-290, -104, 260, 60))
	gun_lbl = _label(17, HORIZONTAL_ALIGNMENT_RIGHT); _corner(gun_lbl, 1, 1, Rect2(-330, -124, 300, 26))
	obj_lbl = _label(17, HORIZONTAL_ALIGNMENT_LEFT); obj_lbl.position = Vector2(34, 30); obj_lbl.size = Vector2(700, 60)
	toast_lbl = _label(18, HORIZONTAL_ALIGNMENT_CENTER); toast_lbl.anchor_left = 0; toast_lbl.anchor_right = 1; toast_lbl.offset_top = 110; toast_lbl.offset_bottom = 140
	help_lbl = _label(13, HORIZONTAL_ALIGNMENT_LEFT); _corner(help_lbl, 0, 1, Rect2(34, -40, 1100, 20))
	help_lbl.text = "WASD move · Shift sprint · Ctrl crouch · Space jump · LMB fire · RMB aim · R reload · 1-3 / wheel guns · F torch · E pick up · F1-F3 quality"
	help_lbl.modulate.a = 0.55
	for l in [ammo_lbl, gun_lbl, obj_lbl, toast_lbl, help_lbl]: add_child(l)
	if not game.story: toast("Greywater. Checkpoint Bravo is overrun. Clear the town.")

func _corner(c: Control, ax: float, ay: float, r: Rect2) -> void:
	c.anchor_left = ax; c.anchor_right = ax; c.anchor_top = ay; c.anchor_bottom = ay
	c.offset_left = r.position.x; c.offset_top = r.position.y; c.offset_right = r.position.x + r.size.x; c.offset_bottom = r.position.y + r.size.y

func _label(sz: int, al: int) -> Label:
	var l := Label.new(); l.add_theme_font_size_override("font_size", sz); l.horizontal_alignment = al
	l.add_theme_color_override("font_color", Color(0.92, 0.9, 0.85)); l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.7))
	l.add_theme_constant_override("shadow_offset_x", 1); l.add_theme_constant_override("shadow_offset_y", 1); l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l

func refresh() -> void:
	var p = game.player
	var g = p.gun()
	ammo_lbl.text = "%d  / %d" % [g.ammo, g.reserve]
	gun_lbl.text = g.name.to_upper()
	if objective_mode:
		obj_lbl.text = ""; return
	obj_lbl.text = "CLEAR GREYWATER    %d / %d dead   ·   you: %d kills, %d headshots" % [game.dead_count(), game.total_z, p.kills, p.headshots]
	if Net.online():
		obj_lbl.text += "\nROOM %s   ·   %d in the squad%s" % [Net.code, Net.peers.size() + 1, "   ·   ping %d ms" % int(Net.rtt)]

func toast(t: String) -> void:
	toast_lbl.text = t; toast_t = 5.0

func show_death(online := false, story := false) -> void:
	death = ColorRect.new(); death.color = Color(0.1, 0, 0, 0.55); death.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT); add_child(death)
	var l := _label(40, HORIZONTAL_ALIGNMENT_CENTER)
	if story: l.text = "YOU DIED\n\nBack to the last checkpoint"
	else: l.text = ("YOU BLED OUT\n\nBack at Checkpoint Bravo in a few seconds" if online else "YOU DIED\n\n%d killed · press Enter to try again" % game.player.kills)
	l.anchor_right = 1; l.anchor_bottom = 1; l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER; death.add_child(l)

func hide_death() -> void:
	if death: death.queue_free(); death = null

func _process(dt: float) -> void:
	toast_t -= dt; toast_lbl.modulate.a = clampf(toast_t, 0, 1)
	toast_lbl.size.x = get_viewport_rect().size.x; toast_lbl.position.x = 0
	var p = game.player
	if p == null: return
	(vignette.material as ShaderMaterial).set_shader_parameter("hurt", clampf((60.0 - p.health) / 60.0, 0, 1))
	(vignette.material as ShaderMaterial).set_shader_parameter("flash", p.hurt_flash)
	queue_redraw()

func _draw() -> void:
	var p = game.player
	if p == null: return
	var c := size / 2
	# crosshair: four ticks that open with spread, fade while aiming down sights
	var gap: float = 6.0 + p.spread_now * 7.0
	var a: float = (1.0 - p.ads) * 0.85
	var col := Color(0.95, 0.95, 0.9, a)
	for d in [Vector2.RIGHT, Vector2.LEFT, Vector2.UP, Vector2.DOWN]:
		draw_line(c + d * gap, c + d * (gap + 9), col, 2.0, true)
	if p.hitmark > 0:
		var hc := Color(1, 0.3, 0.25, p.hitmark)
		for d in [Vector2(1, 1), Vector2(-1, 1), Vector2(1, -1), Vector2(-1, -1)]:
			draw_line(c + d * 7, c + d * 15, hc, 2.5, true)
	# health and stamina bars, bottom left
	var bl := Vector2(34, size.y - 92)
	draw_rect(Rect2(bl, Vector2(260, 12)), Color(0, 0, 0, 0.45))
	var hp: float = p.health / 100.0
	draw_rect(Rect2(bl, Vector2(260 * hp, 12)), Color(0.85, 0.2, 0.15) if hp < 0.35 else Color(0.88, 0.86, 0.8))
	draw_rect(Rect2(bl + Vector2(0, 18), Vector2(260, 5)), Color(0, 0, 0, 0.45))
	draw_rect(Rect2(bl + Vector2(0, 18), Vector2(260 * p.stamina, 5)), Color(0.55, 0.7, 0.75, 0.9))
	draw_string(get_theme_default_font(), bl + Vector2(0, -8), "HEALTH  %d" % int(p.health), HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(0.9, 0.88, 0.82, 0.8))
	# squad list, top right
	if Net.online():
		var y := 34.0
		var f := get_theme_default_font()
		for r in game.remotes.values():
			var st: String = "DEAD" if r.dead else ("DOWN" if r.down else "%d" % int(r.health))
			var rc := Color(1, 0.45, 0.4) if r.down or r.dead else Color(0.88, 0.9, 0.85)
			draw_string(f, Vector2(size.x - 260, y), "%s  %s%s" % [r.pname, st, "  (host)" if r.id == Net.host_id else ""], HORIZONTAL_ALIGNMENT_LEFT, 230, 15, rc)
			y += 20
	if p.down and not p.dead:
		var t := "YOU'RE DOWN · %d s · a teammate can pick you up (hold E)" % int(ceil(p.bleed))
		draw_string(get_theme_default_font(), Vector2(size.x / 2 - 300, size.y * 0.62), t, HORIZONTAL_ALIGNMENT_CENTER, 600, 22, Color(1, 0.5, 0.45))
	var dn = game._downed_near() if game.has_method("_downed_near") and not p.down else null
	if dn:
		var msg := "Hold E to pick up %s" % dn.pname
		draw_string(get_theme_default_font(), Vector2(size.x / 2 - 200, size.y * 0.6), msg, HORIZONTAL_ALIGNMENT_CENTER, 400, 18, Color(0.95, 0.95, 0.9))
		if game.revive_hold > 0: draw_arc(c, 26, -PI / 2, -PI / 2 + TAU * game.revive_hold / 2.0, 40, Color(0.6, 1, 0.6, 0.9), 4.0, true)
	# story: interaction prompt and timers
	if prompt != "":
		draw_string(get_theme_default_font(), Vector2(size.x / 2 - 250, size.y * 0.58), prompt, HORIZONTAL_ALIGNMENT_CENTER, 500, 18, Color(0.95, 0.95, 0.9))
	if timer_text != "":
		draw_string(get_theme_default_font(), Vector2(size.x / 2 - 250, 70), timer_text, HORIZONTAL_ALIGNMENT_CENTER, 500, 24, Color(1, 0.85, 0.6))
	# stealth: how close the nearest unaware zombie is to noticing you
	if game.story and not game.combat:
		var aw := 0.0
		for z in game.zombies:
			if is_instance_valid(z) and z.state in [z.S.IDLE, z.S.FEED, z.S.WANDER]: aw = maxf(aw, z.aware)
		if aw > 0.05:
			draw_arc(c, 34, -PI / 2, -PI / 2 + TAU * clampf(aw, 0, 1), 48, Color(1, 0.75 - aw * 0.5, 0.3, 0.85), 3.0, true)
		if p.crouch > 0.5: draw_string(get_theme_default_font(), c + Vector2(-40, 58), "HIDDEN" if aw < 0.05 else "NOTICED…", HORIZONTAL_ALIGNMENT_CENTER, 80, 12, Color(0.9, 0.9, 0.85, 0.6))
	# reload ring
	if p.reloading > 0:
		var g = p.gun(); var t: float = 1.0 - p.reloading / g.reload_t
		draw_arc(c, 22, -PI / 2, -PI / 2 + TAU * t, 40, Color(1, 1, 1, 0.8), 3.0, true)
