extends Control
## Title screen: name, survivor, and Solo / Host co-op / Join with a room code.

signal chosen(mode: String, code: String)

var name_edit: LineEdit
var look_opt: OptionButton
var code_edit: LineEdit
var url_edit: LineEdit
var status_lbl: Label
var bg_opt: OptionButton
const BGS := [["mechanic", "Mechanic"], ["paramedic", "Paramedic"], ["cop", "Ex-cop"], ["hunter", "Hunter"]]
var busy := false
const LOOKS := [["PM1", "Survivor (M1)"], ["PM2", "Survivor (M2)"], ["PF1", "Survivor (F1)"], ["PF2", "Survivor (F2)"]]

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var bg := ColorRect.new(); bg.color = Color(0.03, 0.04, 0.05, 0.86); bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT); add_child(bg)
	var box := VBoxContainer.new(); box.anchor_left = 0.5; box.anchor_right = 0.5; box.anchor_top = 0.5; box.anchor_bottom = 0.5
	box.offset_left = -240; box.offset_right = 240; box.offset_top = -320; box.offset_bottom = 320; box.add_theme_constant_override("separation", 10)
	add_child(box)
	var title := Label.new(); title.text = "COLDSHORE"; title.add_theme_font_size_override("font_size", 52); title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER; box.add_child(title)
	var sub := Label.new(); sub.text = "Greywater · Calder County"; sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER; sub.modulate.a = 0.6; box.add_child(sub)
	box.add_child(HSeparator.new())
	name_edit = LineEdit.new(); name_edit.placeholder_text = "Your name"; name_edit.max_length = 20; box.add_child(name_edit)
	look_opt = OptionButton.new()
	for l in LOOKS: look_opt.add_item(l[1])
	box.add_child(look_opt)
	var srow := HBoxContainer.new(); box.add_child(srow)
	var bl := Label.new(); bl.text = "Before all this you were a"; bl.modulate.a = 0.7; srow.add_child(bl)
	bg_opt = OptionButton.new(); bg_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for b in BGS: bg_opt.add_item(b[1])
	srow.add_child(bg_opt)
	var st := Button.new(); st.text = "STORY  ·  New game  (The Cordon, Part One)"; st.pressed.connect(func(): _go("story", "")); box.add_child(st)
	if FileAccess.file_exists("user://story_day6.json"):
		var sc := Button.new(); sc.text = "STORY  ·  Continue from last checkpoint"; sc.pressed.connect(func(): _go("story-continue", "")); box.add_child(sc)
	box.add_child(HSeparator.new())
	var solo := Button.new(); solo.text = "Free roam (solo)"; solo.pressed.connect(func(): _go("solo", "")); box.add_child(solo)
	var host := Button.new(); host.text = "Host co-op (up to 6)"; host.pressed.connect(func(): _go("host", "")); box.add_child(host)
	var row := HBoxContainer.new(); box.add_child(row)
	code_edit = LineEdit.new(); code_edit.placeholder_text = "Room code"; code_edit.max_length = 4; code_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	code_edit.text_changed.connect(func(t): code_edit.text = t.to_upper(); code_edit.caret_column = t.length())
	row.add_child(code_edit)
	var join := Button.new(); join.text = "Join"; join.pressed.connect(func(): _go("join", code_edit.text.strip_edges())); row.add_child(join)
	box.add_child(HSeparator.new())
	var ul := Label.new(); ul.text = "Server"; ul.modulate.a = 0.6; box.add_child(ul)
	url_edit = LineEdit.new(); url_edit.text = Net.url; box.add_child(url_edit)
	status_lbl = Label.new(); status_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART; status_lbl.custom_minimum_size = Vector2(440, 60); box.add_child(status_lbl)
	var cfg := ConfigFile.new()
	if cfg.load("user://settings.cfg") == OK:
		name_edit.text = cfg.get_value("me", "name", ""); look_opt.select(cfg.get_value("me", "look", 0)); url_edit.text = cfg.get_value("net", "url", Net.url)
	Net.status.connect(func(t): status_lbl.text = t)
	Net.room_failed.connect(func(w): status_lbl.text = w; busy = false)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

func background() -> String:
	return BGS[bg_opt.selected][0]

func _go(mode: String, code: String) -> void:
	if busy: return
	if mode == "join" and code.length() != 4:
		status_lbl.text = "Room codes are 4 letters."; return
	Net.my_name = name_edit.text.strip_edges() if name_edit.text.strip_edges() != "" else "Survivor"
	Net.my_look = LOOKS[look_opt.selected][0]
	Net.url = url_edit.text.strip_edges()
	var cfg := ConfigFile.new(); cfg.set_value("me", "name", name_edit.text); cfg.set_value("me", "look", look_opt.selected); cfg.set_value("net", "url", Net.url); cfg.save("user://settings.cfg")
	busy = true
	chosen.emit(mode, code)
