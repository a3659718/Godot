extends Node3D
## Main menu with a live 3D backdrop. Also the entry point of the dedicated server
## (`godot --headless --path . -- --server --port 9080`), which skips the UI and starts hosting.

var _ui: Control
var _page: Control
var _cam: Camera3D
var _cam_t: float = 0.0
var _previews: Array[CharacterVisual] = []
var _status: Label
var _connect_btn: Button


func _ready() -> void:
	if GameState.is_dedicated_server:
		_start_dedicated_server.call_deferred()
		return
	get_tree().paused = false
	if GameState.autostart != "":
		_autostart.call_deferred()
		return
	_build_backdrop()
	var layer := CanvasLayer.new()
	add_child(layer)
	_ui = Control.new()
	_ui.set_anchors_preset(Control.PRESET_FULL_RECT)
	_ui.theme = UITheme.get_theme()
	layer.add_child(_ui)
	var shade := ColorRect.new()
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	shade.color = Color(0, 0, 0, 0.0)
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var grad := GradientTexture2D.new()
	var g := Gradient.new()
	g.colors = PackedColorArray([Color(0, 0, 0, 0.78), Color(0, 0, 0, 0.0)])
	grad.gradient = g
	grad.fill_to = Vector2(1, 0)
	var tr := TextureRect.new()
	tr.texture = grad
	tr.set_anchors_preset(Control.PRESET_FULL_RECT)
	tr.anchor_right = 0.75
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ui.add_child(tr)
	Net.connected.connect(_on_net_connected)
	Net.connection_failed.connect(_on_net_failed)
	Net.status_changed.connect(_on_net_status)
	_show_main()


func _autostart() -> void:
	var what := GameState.autostart
	GameState.autostart = ""
	match what:
		"campaign":
			GameState.start_campaign(GameState.level_index)
		"versus":
			GameState.start_local_versus()
		"practice":
			GameState.start_practice()
		"online":
			Net.connected.connect(GameState.start_online, CONNECT_ONE_SHOT)
			Net.join(GameState.server_url)


func _start_dedicated_server() -> void:
	if Net.host(GameState.server_port) != OK:
		get_tree().quit(1)
		return
	GameState.mode = GameState.Mode.ONLINE
	get_tree().change_scene_to_file(GameState.GAME_SCENE)


# ================================================================ backdrop

func _build_backdrop() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.55, 0.72, 0.9)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.9, 0.9, 1.0)
	env.ambient_light_energy = 0.8
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.glow_enabled = not GameState.is_low_quality()
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, 40, 0)
	sun.light_energy = 1.2
	add_child(sun)
	var lb := LevelBuilder.new()
	add_child(lb)
	lb.build(LevelDB.CAMPAIGN[2])
	for i in 2:
		var v := CharacterVisual.new()
		v.position = Vector3(-0.35 + i * 0.75, 0, 15.6 - i * 0.6)
		add_child(v)
		v.setup(GameState.p_characters[i])
		v.set_weapon(WeaponDB.SMG if i == 0 else WeaponDB.PISTOL)
		v.rotation.y = -0.7 - i * 0.45  # turned toward the orbiting menu camera
		_previews.append(v)
	_cam = Camera3D.new()
	_cam.fov = 45.0
	add_child(_cam)
	_cam.current = true


func _set_preview(i: int, character: String) -> void:
	var old := _previews[i]
	var v := CharacterVisual.new()
	v.transform = old.transform
	add_child(v)
	v.setup(character)
	v.set_weapon(WeaponDB.SMG if i == 0 else WeaponDB.PISTOL)
	old.queue_free()
	_previews[i] = v


func _process(delta: float) -> void:
	if _cam == null:
		return
	_cam_t += delta * 0.12
	var focus := Vector3(0, 1.0, 15.3)
	var off := Vector3(4.2 + sin(_cam_t) * 0.6, 2.6, -3.2 + cos(_cam_t) * 1.2)
	_cam.global_transform = Transform3D(Basis.looking_at(-off, Vector3.UP), focus + off)
	for v in _previews:
		if is_instance_valid(v) and v.anim_tree:
			v.update_state(delta, {"speed": 0.0, "two_handed": v == _previews[0], "cheer": false})


# ================================================================ pages

func _new_page(title: String) -> VBoxContainer:
	if _page:
		_page.queue_free()
	var panel := PanelContainer.new()
	panel.anchor_top = 0.0
	panel.anchor_bottom = 1.0
	panel.offset_left = 48
	panel.offset_right = 560
	panel.offset_top = 36
	panel.offset_bottom = -36
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	panel.add_child(scroll)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 12)
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(box)
	_ui.add_child(panel)
	_page = panel
	_focus_first.call_deferred(box)
	if title != "":
		box.add_child(UITheme.label(title, 34, UITheme.ACCENT))
	return box


func _show_main() -> void:
	var box := _new_page("")
	box.add_child(UITheme.label("TUNNEL BREACH", 52, UITheme.ACCENT))
	box.add_child(UITheme.label("2.5D tactical shooter on a speeding train", 20, Color(0.85, 0.88, 0.95)))
	var lang := UITheme.button("English" if I18n.is_zh() else "中文", func() -> void:
		GameState.language = "en" if I18n.is_zh() else "zh"
		GameState.apply_language()
		GameState.save_settings()
		_show_main(), 160)
	lang.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	box.add_child(lang)
	box.add_child(_spacer(6))
	box.add_child(UITheme.button("Campaign", _show_campaign))
	box.add_child(UITheme.button("Practice vs Bots", _show_practice))
	box.add_child(UITheme.button("Local Versus (same screen)", _show_versus))
	box.add_child(UITheme.button("Online Versus", _show_online))
	box.add_child(UITheme.button("Settings", _show_settings))
	box.add_child(UITheme.button("How to Play", _show_howto))
	if not OS.has_feature("web"):
		box.add_child(UITheme.button("Quit", func() -> void: get_tree().quit()))
	box.add_child(_spacer(8))
	box.add_child(UITheme.label("Art: KayKit (Kay Lousberg) & Kenney - CC0", 14, Color(1, 1, 1, 0.5)))


func _show_campaign() -> void:
	var box := _new_page("CAMPAIGN")
	var total := LevelDB.CAMPAIGN.size() * 3
	box.add_child(UITheme.label(tr("Stars collected: %d / %d") % [GameState.total_stars(), total], 18, Color(1.0, 0.85, 0.4)))
	box.add_child(_character_picker("Your character", 0))
	const GOALS := {"eliminate": "CLEAR", "waves": "SURVIVE WAVES", "exit": "REACH EXIT", "boss": "BOSS"}
	for chapter in LevelDB.CHAPTERS:
		box.add_child(_spacer(4))
		box.add_child(UITheme.label(String(chapter[0]), 22, UITheme.ACCENT))
		for i: int in chapter[1]:
			var lv: Dictionary = LevelDB.CAMPAIGN[i]
			var locked := i >= GameState.campaign_unlocked
			var stars := int(GameState.stage_stars.get(i, 0))
			var star_text := "*".repeat(stars) + "-".repeat(3 - stars)
			var goal: String = GOALS.get(String(lv.get("objective", "eliminate")), "CLEAR")
			var text := (tr("LOCKED") + "   " + tr(String(lv["title"]))) if locked else "%s   [%s]" % [tr(String(lv["title"])), star_text]
			var idx := i
			var b := UITheme.button(text, func() -> void: GameState.start_campaign(idx), 440)
			b.alignment = HORIZONTAL_ALIGNMENT_LEFT
			b.disabled = locked
			box.add_child(b)
			var d := UITheme.label("%s  -  %s" % [tr(goal), tr(String(lv["subtitle"]))], 15, Color(0.8, 0.82, 0.9))
			d.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			d.custom_minimum_size.x = 440
			box.add_child(d)
	box.add_child(_spacer(6))
	box.add_child(UITheme.button("Back", _show_main))


func _show_versus() -> void:
	var box := _new_page("LOCAL VERSUS")
	box.add_child(_character_picker("Player 1", 0))
	box.add_child(_character_picker("Player 2", 1))
	var row := HBoxContainer.new()
	row.add_child(UITheme.label("Kills to win ", 20))
	var ob := OptionButton.new()
	for k in [3, 5, 10, 15]:
		ob.add_item(str(k))
	ob.select([3, 5, 10, 15].find(GameState.kills_to_win) if [3, 5, 10, 15].has(GameState.kills_to_win) else 1)
	ob.item_selected.connect(func(i: int) -> void: GameState.kills_to_win = [3, 5, 10, 15][i])
	row.add_child(ob)
	box.add_child(row)
	var map_row := HBoxContainer.new()
	map_row.add_child(UITheme.label("Map ", 20))
	var maps := LevelDB.VERSUS.keys()
	var mb := OptionButton.new()
	for k in maps:
		mb.add_item(tr(String(LevelDB.VERSUS[k]["title"]).replace("Versus - ", "")))
	mb.select(maxi(maps.find(GameState.versus_map), 0))
	mb.item_selected.connect(func(i: int) -> void: GameState.versus_map = maps[i])
	map_row.add_child(mb)
	box.add_child(map_row)
	var help := UITheme.label(I18n.long("versus_help"), 15, Color(0.82, 0.85, 0.92))
	help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(help)
	box.add_child(UITheme.button("Start Match", func() -> void:
		GameState.save_settings()
		GameState.start_local_versus()))
	box.add_child(UITheme.button("Back", _show_main))


func _show_practice() -> void:
	var box := _new_page("PRACTICE VS BOTS")
	box.add_child(_character_picker("Your character", 0))
	box.add_child(_option_row("Map ", LevelDB.VERSUS.keys().map(func(k: String) -> String:
		return String(LevelDB.VERSUS[k]["title"]).replace("Versus - ", "")),
		maxi(LevelDB.VERSUS.keys().find(GameState.versus_map), 0),
		func(i: int) -> void: GameState.versus_map = LevelDB.VERSUS.keys()[i]))
	box.add_child(_option_row("Bots ", ["1", "2", "3", "4", "5", "6", "7"], GameState.practice_bots - 1,
		func(i: int) -> void: GameState.practice_bots = i + 1))
	box.add_child(_option_row("Difficulty ", ["Easy", "Normal", "Hard"], GameState.practice_difficulty,
		func(i: int) -> void: GameState.practice_difficulty = i))
	var kills := [3, 5, 10, 15]
	box.add_child(_option_row("Kills to win ", ["3", "5", "10", "15"], maxi(kills.find(GameState.kills_to_win), 0),
		func(i: int) -> void: GameState.kills_to_win = kills[i]))
	var help := UITheme.label("Free-for-all against computer players. Bots hunt you down, grab items and respawn.", 15, Color(0.82, 0.85, 0.92))
	help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	help.custom_minimum_size.x = 440
	box.add_child(help)
	box.add_child(UITheme.button("Start Practice", func() -> void:
		GameState.save_settings()
		GameState.start_practice()))
	box.add_child(UITheme.button("Back", _show_main))


func _option_row(title: String, items: Array, selected: int, on_select: Callable) -> Control:
	var row := HBoxContainer.new()
	row.add_child(UITheme.label(tr(title), 20))
	var ob := OptionButton.new()
	for t in items:
		ob.add_item(tr(String(t)))
	ob.select(clampi(selected, 0, items.size() - 1))
	ob.item_selected.connect(on_select)
	row.add_child(ob)
	return row


func _show_online() -> void:
	var box := _new_page("ONLINE VERSUS")
	box.add_child(UITheme.label("Name", 18))
	var name_edit := LineEdit.new()
	name_edit.text = GameState.player_name
	name_edit.max_length = 16
	name_edit.text_changed.connect(func(t: String) -> void: GameState.player_name = t)
	box.add_child(name_edit)
	box.add_child(UITheme.label("Server address (ws:// or wss://)", 18))
	var url_edit := LineEdit.new()
	url_edit.text = GameState.server_url
	url_edit.placeholder_text = "wss://your-server.onrender.com"
	url_edit.text_changed.connect(func(t: String) -> void: GameState.server_url = t)
	box.add_child(url_edit)
	box.add_child(_character_picker("Character", 0))
	_connect_btn = UITheme.button("Connect", func() -> void:
		GameState.save_settings()
		_connect_btn.disabled = true
		if Net.join(GameState.server_url) != OK:
			_connect_btn.disabled = false)
	box.add_child(_connect_btn)
	_status = UITheme.label("", 16, Color(1, 0.85, 0.5))
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(_status)
	var help := UITheme.label(I18n.long("online_help"), 15, Color(0.82, 0.85, 0.92))
	help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(help)
	box.add_child(UITheme.button("Back", func() -> void:
		Net.leave()
		_show_main()))


func _show_settings() -> void:
	var box := _new_page("SETTINGS")
	var hap := CheckButton.new()
	hap.text = "Vibration (haptics)"
	hap.button_pressed = GameState.haptics
	hap.toggled.connect(func(on: bool) -> void: GameState.haptics = on)
	box.add_child(hap)
	box.add_child(UITheme.label("Sound volume", 18))
	var vol := HSlider.new()
	vol.min_value = 0.0
	vol.max_value = 1.0
	vol.step = 0.05
	vol.value = GameState.sfx_volume
	vol.custom_minimum_size = Vector2(300, 32)
	vol.value_changed.connect(func(v: float) -> void:
		GameState.sfx_volume = v
		Audio.play("ui"))
	box.add_child(vol)
	var row := HBoxContainer.new()
	row.add_child(UITheme.label("Touch controls ", 18))
	var tm := OptionButton.new()
	for t in ["Auto", "Always on", "Off"]:
		tm.add_item(t)
	tm.select(GameState.touch_mode)
	tm.item_selected.connect(func(i: int) -> void: GameState.touch_mode = i)
	row.add_child(tm)
	box.add_child(row)
	var lrow := HBoxContainer.new()
	lrow.add_child(UITheme.label("Language ", 18))
	var lo := OptionButton.new()
	for t in ["Auto", "English", "中文"]:
		lo.add_item(t)
	lo.select(["auto", "en", "zh"].find(GameState.language))
	lo.item_selected.connect(func(i: int) -> void:
		GameState.language = ["auto", "en", "zh"][i]
		GameState.apply_language()
		GameState.save_settings()
		_show_settings())
	lrow.add_child(lo)
	box.add_child(lrow)
	var grow := HBoxContainer.new()
	grow.add_child(UITheme.label("Graphics ", 18))
	var go := OptionButton.new()
	for t in ["Auto", "Low (faster)", "High"]:
		go.add_item(t)
	go.select(GameState.quality + 1)
	go.item_selected.connect(func(i: int) -> void: GameState.quality = i - 1)
	grow.add_child(go)
	box.add_child(grow)
	box.add_child(UITheme.button("Save & Back", func() -> void:
		GameState.save_settings()
		_show_main()))


func _show_howto() -> void:
	var box := _new_page("HOW TO PLAY")
	var text := UITheme.label(I18n.long("howto"), 16, Color(0.9, 0.92, 0.97))
	text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	text.custom_minimum_size.x = 460
	box.add_child(text)
	box.add_child(UITheme.button("Back", _show_main))


func _character_picker(title: String, index: int) -> Control:
	var row := HBoxContainer.new()
	row.add_child(UITheme.label(tr(title) + "  ", 18))
	var ob := OptionButton.new()
	for c in GameState.CHARACTERS:
		ob.add_item(tr(c.replace("_", " ")))
	ob.select(maxi(GameState.CHARACTERS.find(GameState.p_characters[index]), 0))
	ob.item_selected.connect(func(i: int) -> void:
		GameState.p_characters[index] = GameState.CHARACTERS[i]
		_set_preview(index, GameState.CHARACTERS[i]))
	row.add_child(ob)
	return row


## Lets the arrow keys / gamepad d-pad navigate the menu (Enter or Space presses the button).
func _focus_first(box: Control) -> void:
	if not is_instance_valid(box):
		return
	for c in box.get_children():
		if c is Button and not (c as Button).disabled:
			(c as Button).grab_focus()
			return


func _spacer(h: float) -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(1, h)
	return c


# ================================================================ online callbacks

func _on_net_connected() -> void:
	if GameState.is_dedicated_server:
		return
	GameState.start_online()


func _on_net_failed() -> void:
	if _connect_btn and is_instance_valid(_connect_btn):
		_connect_btn.disabled = false


func _on_net_status(text: String) -> void:
	if _status and is_instance_valid(_status):
		_status.text = text
