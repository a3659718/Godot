class_name GameHUD
extends CanvasLayer
## In-game HUD built in code: player panels, tunnel countdown + warnings, objective / scoreboard,
## kill feed, hit markers, damage vignette, touch controls, pause menu and end-of-round panel.
## Labels only change when their values change (no per-frame string allocation).

signal pause_toggled(paused: bool)

var game: Node
var root: Control
var touch_layers: Array[TouchControls] = []

var _panels: Array[Dictionary] = []
var _phase_label: Label
var _warning_label: Label
var _objective_label: Label
var _score_label: Label
var _status_label: Label
var _banner: VBoxContainer
var _killfeed: VBoxContainer
var _vignette: ColorRect
var _vignette_mat: ShaderMaterial
var _vignette_v: float = 0.0
var _hitmarkers: Array[TextureRect] = []
var _hit_t: PackedFloat32Array = PackedFloat32Array()
var _hit_world: Array[Vector3] = []
var _end_panel: PanelContainer
var _end_box: VBoxContainer
var _pause_panel: PanelContainer
var _pause_button: Button
var _tunnel: TunnelCycleManager
var _shown_secs: int = -1
var _warning_tween: Tween
var _paused: bool = false


func setup(g: Node, tunnel: TunnelCycleManager) -> void:
	game = g
	_tunnel = tunnel
	layer = 10
	process_mode = Node.PROCESS_MODE_ALWAYS
	root = Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.theme = UITheme.get_theme()
	add_child(root)

	_vignette = ColorRect.new()
	_vignette.set_anchors_preset(Control.PRESET_FULL_RECT)
	_vignette.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_vignette_mat = ShaderMaterial.new()
	var sh := Shader.new()
	sh.code = "shader_type canvas_item;\nuniform float intensity = 0.0;\nvoid fragment(){ vec2 d = UV - 0.5; float v = smoothstep(0.3, 0.8, length(d) * 1.45); COLOR = vec4(0.75, 0.0, 0.0, v * intensity); }"
	_vignette_mat.shader = sh
	_vignette.material = _vignette_mat
	root.add_child(_vignette)

	_phase_label = _top_label(Vector2(0.5, 0), 14, 30)
	_warning_label = _top_label(Vector2(0.5, 0), 58, 34)
	_warning_label.add_theme_color_override("font_color", Color(1, 0.4, 0.3))
	_warning_label.visible = false
	_objective_label = _top_label(Vector2(0.5, 0), 102, 22)
	_score_label = _top_label(Vector2(0.5, 0), 102, 30)
	_status_label = _top_label(Vector2(0.5, 0.5), -140, 30)

	_killfeed = VBoxContainer.new()
	_killfeed.anchor_left = 1.0
	_killfeed.anchor_right = 1.0
	_killfeed.offset_left = -380
	_killfeed.offset_right = -20
	_killfeed.offset_top = 150
	_killfeed.alignment = BoxContainer.ALIGNMENT_BEGIN
	_killfeed.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_killfeed)

	var hit_tex := load("res://assets/sprites/hit.png") as Texture2D
	for i in 6:
		var tr := TextureRect.new()
		tr.texture = hit_tex
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		tr.custom_minimum_size = Vector2(36, 36)
		tr.size = Vector2(36, 36)
		tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tr.visible = false
		root.add_child(tr)
		_hitmarkers.append(tr)
		_hit_t.append(0.0)
		_hit_world.append(Vector3.ZERO)

	_pause_button = Button.new()
	_pause_button.text = "II"
	_pause_button.anchor_left = 1.0
	_pause_button.anchor_right = 1.0
	_pause_button.offset_left = -76
	_pause_button.offset_right = -16
	_pause_button.offset_top = 14
	_pause_button.offset_bottom = 66
	_pause_button.focus_mode = Control.FOCUS_NONE
	_pause_button.pressed.connect(toggle_pause)
	root.add_child(_pause_button)

	_build_pause_panel()
	_build_end_panel()
	if _tunnel:
		_tunnel.phase_warning.connect(_on_phase_warning)
		_tunnel.phase_changed.connect(_on_phase_changed)


func _top_label(anchor: Vector2, y: float, size: int) -> Label:
	var l := UITheme.label("", size)
	l.anchor_left = anchor.x
	l.anchor_right = anchor.x
	l.anchor_top = anchor.y
	l.anchor_bottom = anchor.y
	l.offset_left = -420
	l.offset_right = 420
	l.offset_top = y
	l.offset_bottom = y + size + 16
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(l)
	return l


# ================================================================ player panels

func add_player_panel(s: Soldier, right_side: bool) -> void:
	var panel := PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if right_side:
		panel.anchor_left = 1.0
		panel.anchor_right = 1.0
		panel.offset_left = -330
		panel.offset_right = -96
	else:
		panel.offset_left = 16
		panel.offset_right = 270
	panel.offset_top = 14
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	panel.add_child(box)
	var name_l := UITheme.label(s.display_name, 18, s.label_color)
	box.add_child(name_l)
	var hp := _bar(Color(0.9, 0.25, 0.25), s.max_health)
	box.add_child(hp)
	var ar := _bar(Color(0.3, 0.6, 1.0), s.max_armor)
	ar.custom_minimum_size.y = 8
	box.add_child(ar)
	var weapon_l := UITheme.label("", 18)
	box.add_child(weapon_l)
	var extra_l := UITheme.label("", 16, Color(0.85, 0.85, 0.9))
	box.add_child(extra_l)
	root.add_child(panel)
	_panels.append({"soldier": s, "hp": hp, "armor": ar, "weapon": weapon_l, "extra": extra_l, "key": ""})


func _bar(color: Color, max_v: int) -> ProgressBar:
	var b := ProgressBar.new()
	b.max_value = max_v
	b.value = max_v
	b.show_percentage = false
	b.custom_minimum_size = Vector2(220, 14)
	b.add_theme_stylebox_override("fill", UITheme.bar_fill(color))
	b.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return b


func add_touch(layout: TouchControls.Layout) -> TouchControls:
	var t := TouchControls.new()
	root.add_child(t)
	root.move_child(t, 1)  # above the vignette, below everything else
	t.setup(layout)
	touch_layers.append(t)
	return t


# ================================================================ texts

func set_objective(text: String) -> void:
	if _objective_label.text != text:
		_objective_label.text = text


func set_scoreboard(text: String) -> void:
	if _score_label.text != text:
		_score_label.text = text


func set_status(text: String) -> void:
	if _status_label.text != text:
		_status_label.text = text


func show_banner(title: String, subtitle: String) -> void:
	if _banner:
		_banner.queue_free()
	_banner = VBoxContainer.new()
	_banner.set_anchors_preset(Control.PRESET_CENTER)
	_banner.offset_left = -500
	_banner.offset_right = 500
	_banner.offset_top = -150
	_banner.offset_bottom = -40
	_banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var t := UITheme.label(title, 44, UITheme.ACCENT)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner.add_child(t)
	var st := UITheme.label(subtitle, 22)
	st.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner.add_child(st)
	root.add_child(_banner)
	var tw := create_tween()
	tw.tween_interval(2.6)
	tw.tween_property(_banner, "modulate:a", 0.0, 0.8)


func push_killfeed(text: String, color: Color = Color.WHITE) -> void:
	var l := UITheme.label(text, 18, color)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_killfeed.add_child(l)
	if _killfeed.get_child_count() > 5:
		_killfeed.get_child(0).queue_free()
	var tw := create_tween()
	tw.tween_interval(4.0)
	tw.tween_property(l, "modulate:a", 0.0, 0.6)
	tw.tween_callback(l.queue_free)


func show_hitmarker(world_pos: Vector3, kill: bool) -> void:
	for i in _hitmarkers.size():
		if _hit_t[i] <= 0.0:
			_hit_t[i] = 0.25
			_hit_world[i] = world_pos
			_hitmarkers[i].modulate = Color(1, 0.25, 0.2) if kill else Color(1, 1, 1)
			_hitmarkers[i].visible = true
			return


func pulse_damage(amount: int) -> void:
	_vignette_v = minf(_vignette_v + amount / 40.0, 0.9)


# ================================================================ tunnel

func _on_phase_warning(seconds_left: int, entering: bool) -> void:
	_warning_label.text = tr(String(_tunnel.labels["warn_dark"] if entering else _tunnel.labels["warn_bright"])) % seconds_left
	_warning_label.visible = true
	_warning_label.pivot_offset = _warning_label.size * 0.5
	if _warning_tween:
		_warning_tween.kill()
	_warning_label.scale = Vector2.ONE * 1.25
	_warning_tween = create_tween()
	_warning_tween.tween_property(_warning_label, "scale", Vector2.ONE, 0.3).set_trans(Tween.TRANS_BACK)


func _on_phase_changed(is_tunnel: bool) -> void:
	_shown_secs = -1
	if _warning_tween:
		_warning_tween.kill()
	_warning_label.text = String(_tunnel.labels["dark_banner"] if is_tunnel else _tunnel.labels["bright_banner"])
	_warning_label.scale = Vector2.ONE
	_warning_label.visible = true
	_warning_tween = create_tween()
	_warning_tween.tween_interval(1.2)
	_warning_tween.tween_callback(_warning_label.hide)


# ================================================================ per-frame

func _process(delta: float) -> void:
	if _tunnel:
		var secs := int(ceil(_tunnel.time_left))
		if secs != _shown_secs:
			_shown_secs = secs
			_phase_label.text = "%s  %ds" % [tr(_tunnel.labels["dark"] if _tunnel.is_tunnel() else _tunnel.labels["bright"]), secs]
			_phase_label.modulate = Color(0.6, 0.75, 1.0) if _tunnel.is_tunnel() else Color(1, 1, 0.85)
	for p in _panels:
		_update_panel(p)
	for t in touch_layers:
		if t.get_meta("soldier", null) is Soldier:
			t.update_from(t.get_meta("soldier"))
	if _vignette_v > 0.0:
		_vignette_v = maxf(_vignette_v - delta * 1.5, 0.0)
	var low := 0.0
	for p in _panels:
		var s: Soldier = p["soldier"]
		if is_instance_valid(s) and not s.is_dead and s.health < 30:
			low = 0.25 + 0.1 * sin(Time.get_ticks_msec() * 0.008)
	_vignette_mat.set_shader_parameter("intensity", maxf(_vignette_v, low))
	var cam := get_viewport().get_camera_3d()
	for i in _hitmarkers.size():
		if _hit_t[i] <= 0.0:
			continue
		_hit_t[i] -= delta
		if cam and not cam.is_position_behind(_hit_world[i]):
			_hitmarkers[i].position = cam.unproject_position(_hit_world[i]) - Vector2(18, 18)
		if _hit_t[i] <= 0.0:
			_hitmarkers[i].visible = false


func _update_panel(p: Dictionary) -> void:
	var s: Soldier = p["soldier"]
	if not is_instance_valid(s):
		return
	(p["hp"] as ProgressBar).value = s.health
	(p["armor"] as ProgressBar).value = s.armor
	(p["armor"] as ProgressBar).visible = s.armor > 0
	var def := s.current_def()
	var reserve := s.current_reserve()
	var key := "%d|%d|%d|%d|%s|%d" % [s.current_weapon_index(), s.current_mag(), reserve, s.grenades, s.is_reloading(), int(s.dash_ready_ratio() >= 1.0)]
	if key == p["key"]:
		return
	p["key"] = key
	var res := tr("INF") if reserve < 0 else str(reserve)
	(p["weapon"] as Label).text = "%s  %d / %s%s" % [tr(def["name"]), s.current_mag(), res, tr("  RELOADING") if s.is_reloading() else ""]
	(p["extra"] as Label).text = tr("Grenades x%d    Dash %s") % [s.grenades, tr("READY") if s.dash_ready_ratio() >= 1.0 else "..."]


# ================================================================ end / pause panels

func _build_end_panel() -> void:
	_end_panel = PanelContainer.new()
	_end_panel.set_anchors_preset(Control.PRESET_CENTER)
	_end_panel.offset_left = -300
	_end_panel.offset_right = 300
	_end_panel.offset_top = -170
	_end_panel.offset_bottom = 170
	_end_panel.visible = false
	_end_box = VBoxContainer.new()
	_end_box.alignment = BoxContainer.ALIGNMENT_CENTER
	_end_box.add_theme_constant_override("separation", 14)
	_end_panel.add_child(_end_box)
	root.add_child(_end_panel)


## buttons: Array of [label, Callable]
func show_end(title: String, subtitle: String, color: Color, buttons: Array) -> void:
	for c in _end_box.get_children():
		c.queue_free()
	var t := UITheme.label(title, 48, color)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_end_box.add_child(t)
	var st := UITheme.label(subtitle, 22)
	st.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	st.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_end_box.add_child(st)
	for b in buttons:
		var btn := UITheme.button(b[0], b[1], 300)
		btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		_end_box.add_child(btn)
	_end_panel.visible = true
	for tl in touch_layers:
		tl.visible = false
	_focus_first.call_deferred(_end_box)


func hide_end() -> void:
	_end_panel.visible = false
	for tl in touch_layers:
		tl.visible = true


func _build_pause_panel() -> void:
	_pause_panel = PanelContainer.new()
	_pause_panel.set_anchors_preset(Control.PRESET_CENTER)
	_pause_panel.offset_left = -220
	_pause_panel.offset_right = 220
	_pause_panel.offset_top = -170
	_pause_panel.offset_bottom = 170
	_pause_panel.visible = false
	var box := VBoxContainer.new()
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", 12)
	_pause_panel.add_child(box)
	var t := UITheme.label("PAUSED", 40, UITheme.ACCENT)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(t)
	box.add_child(UITheme.button("Resume", toggle_pause, 300))
	if GameState.mode != GameState.Mode.ONLINE:
		box.add_child(UITheme.button("Restart", func() -> void:
			get_tree().paused = false
			get_tree().reload_current_scene(), 300))
	box.add_child(UITheme.button("Main Menu", GameState.go_to_menu, 300))
	root.add_child(_pause_panel)


func toggle_pause() -> void:
	_paused = not _paused
	_pause_panel.visible = _paused
	if _paused:
		_focus_first.call_deferred(_pause_panel.get_child(0))
	if GameState.mode != GameState.Mode.ONLINE:
		get_tree().paused = _paused
	pause_toggled.emit(_paused)


## Arrow keys / d-pad + Enter work in the end and pause panels.
func _focus_first(box: Node) -> void:
	if not is_instance_valid(box):
		return
	for c in box.get_children():
		if c is Button:
			(c as Button).grab_focus()
			return


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		var k := event as InputEventKey
		if k.physical_keycode == KEY_ESCAPE or k.physical_keycode == KEY_P:
			if not _end_panel.visible:
				toggle_pause()
	elif event is InputEventJoypadButton and event.pressed and (event as InputEventJoypadButton).button_index == JOY_BUTTON_START:
		toggle_pause()
