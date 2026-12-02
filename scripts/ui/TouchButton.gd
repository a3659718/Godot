class_name TouchButton
extends Control
## Round multi-touch button drawn with _draw(). Held while any finger is on it.

signal pressed_changed(pressed: bool)

@export var radius: float = 46.0
@export var text: String = "A"
@export var color: Color = Color(1, 1, 1, 0.22)
@export var pressed_color: Color = Color(1.0, 0.55, 0.2, 0.6)
@export var font_size: int = 20

var cooldown_ratio: float = 1.0  # 0..1, drawn as an arc (e.g. dash cooldown)
var badge: String = ""           # small counter (e.g. grenades left)

var _touches: Dictionary = {}


func _ready() -> void:
	add_to_group("touch_buttons")
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = Vector2(radius, radius) * 2.0
	size = custom_minimum_size


func is_pressed() -> bool:
	return not _touches.is_empty()


func contains_screen_point(p: Vector2) -> bool:
	if not is_visible_in_tree():
		return false
	var local := get_global_transform_with_canvas().affine_inverse() * p
	return local.distance_to(size * 0.5) <= radius * 1.1


func _input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	if event is InputEventScreenTouch:
		var t := event as InputEventScreenTouch
		if t.pressed and contains_screen_point(t.position):
			var was := is_pressed()
			_touches[t.index] = true
			if not was:
				pressed_changed.emit(true)
			queue_redraw()
			get_viewport().set_input_as_handled()
		elif not t.pressed and _touches.has(t.index):
			_touches.erase(t.index)
			if not is_pressed():
				pressed_changed.emit(false)
			queue_redraw()
	elif event is InputEventScreenDrag:
		var d := event as InputEventScreenDrag
		if _touches.has(d.index) and not contains_screen_point(d.position):
			_touches.erase(d.index)
			if not is_pressed():
				pressed_changed.emit(false)
			queue_redraw()


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_VISIBILITY_CHANGED:
		_touches.clear()


func set_cooldown(ratio: float) -> void:
	if absf(ratio - cooldown_ratio) > 0.02:
		cooldown_ratio = ratio
		queue_redraw()


func set_badge(b: String) -> void:
	if b != badge:
		badge = b
		queue_redraw()


func _draw() -> void:
	var c := size * 0.5
	draw_circle(c, radius, pressed_color if is_pressed() else color)
	draw_arc(c, radius, 0.0, TAU, 40, Color(1, 1, 1, 0.45), 2.5, true)
	if cooldown_ratio < 0.999:
		draw_arc(c, radius - 4.0, -PI * 0.5, -PI * 0.5 + TAU * cooldown_ratio, 40, Color(0.3, 0.9, 1.0, 0.9), 5.0, true)
	var font := get_theme_default_font()
	var label := tr(text)
	var ts := font.get_string_size(label, HORIZONTAL_ALIGNMENT_CENTER, -1, font_size)
	draw_string(font, c + Vector2(-ts.x * 0.5, ts.y * 0.3), label, HORIZONTAL_ALIGNMENT_CENTER, -1, font_size, Color(1, 1, 1, 0.95))
	if badge != "":
		var bp := c + Vector2(radius * 0.7, -radius * 0.7)
		draw_circle(bp, 13.0, Color(0.9, 0.3, 0.2, 0.95))
		var bs := font.get_string_size(badge, HORIZONTAL_ALIGNMENT_CENTER, -1, 16)
		draw_string(font, bp + Vector2(-bs.x * 0.5, bs.y * 0.3), badge, HORIZONTAL_ALIGNMENT_CENTER, -1, 16, Color.WHITE)
