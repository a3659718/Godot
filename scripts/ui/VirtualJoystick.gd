class_name VirtualJoystick
extends Control
## Floating multi-touch virtual joystick, drawn with _draw() (no textures).
##
## The Control's own rect is the touch zone (e.g. left or right half of the screen).
## A finger landing inside the zone spawns the stick under it ("floating" mode) and
## owns it until released, so two sticks work simultaneously on a phone.
##
## Read from gameplay code:
##   output       -> deadzone-remapped vector, length 0..1 (use for movement)
##   raw_vector   -> unscaled vector, length 0..1 (use for aim + fire threshold)
##   is_active()  -> a finger is currently on this stick
##   is_past_fire_threshold()

signal stick_changed(output: Vector2)
signal stick_released

@export var base_radius: float = 110.0
@export var knob_radius: float = 44.0
@export_range(0.0, 0.5) var deadzone: float = 0.15
@export_range(0.0, 1.0) var fire_threshold: float = 0.75
## When true the stick re-centers under the finger on touch; otherwise it stays at its rest position.
@export var floating: bool = true
## Rest position of the idle stick, as a fraction of this Control's size.
@export var rest_position_ratio: Vector2 = Vector2(0.25, 0.72)
@export var show_fire_ring: bool = false
@export var base_color: Color = Color(1, 1, 1, 0.14)
@export var ring_color: Color = Color(1, 1, 1, 0.35)
@export var knob_color: Color = Color(1, 1, 1, 0.55)
@export var fire_color: Color = Color(1.0, 0.35, 0.25, 0.8)

var output: Vector2 = Vector2.ZERO
var raw_vector: Vector2 = Vector2.ZERO

var _touch_index: int = -1
var _center: Vector2 = Vector2.ZERO
var _knob: Vector2 = Vector2.ZERO


func _ready() -> void:
	# Touches are handled in _input(); never let this Control swallow GUI events.
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	resized.connect(_reset_to_rest)
	_reset_to_rest()


func is_active() -> bool:
	return _touch_index != -1


func is_past_fire_threshold() -> bool:
	return _touch_index != -1 and raw_vector.length() >= fire_threshold


func _input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		var touch := event as InputEventScreenTouch
		if touch.pressed:
			if _touch_index != -1 or not is_visible_in_tree():
				return
			var local_pos := _to_local(touch)
			if not Rect2(Vector2.ZERO, size).has_point(local_pos):
				return
			for b in get_tree().get_nodes_in_group("touch_buttons"):
				if (b as TouchButton).contains_screen_point(touch.position):
					return  # the finger landed on a button, not on the stick
			_touch_index = touch.index
			_center = local_pos if floating else _rest_position()
			_update_knob(local_pos)
			get_viewport().set_input_as_handled()
		elif touch.index == _touch_index:
			_release()
			get_viewport().set_input_as_handled()
	elif event is InputEventScreenDrag:
		var drag := event as InputEventScreenDrag
		if drag.index == _touch_index:
			_update_knob(_to_local(drag))
			get_viewport().set_input_as_handled()


func _notification(what: int) -> void:
	# Release on app pause / focus loss so the player doesn't keep running or firing.
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_APPLICATION_PAUSED \
			or what == NOTIFICATION_VISIBILITY_CHANGED:
		if _touch_index != -1:
			_release()


func _to_local(event: InputEvent) -> Vector2:
	# make_input_local() handles CanvasLayer + stretch transforms correctly.
	var local_event := make_input_local(event)
	if local_event is InputEventScreenTouch:
		return (local_event as InputEventScreenTouch).position
	return (local_event as InputEventScreenDrag).position


func _update_knob(local_pos: Vector2) -> void:
	var delta := local_pos - _center
	var dist := delta.length()
	if dist > base_radius:
		delta = delta / dist * base_radius
		dist = base_radius
	_knob = _center + delta
	raw_vector = delta / base_radius
	var strength := dist / base_radius
	if strength < deadzone:
		output = Vector2.ZERO
	else:
		output = raw_vector.normalized() * inverse_lerp(deadzone, 1.0, strength)
	stick_changed.emit(output)
	queue_redraw()


func _release() -> void:
	_touch_index = -1
	output = Vector2.ZERO
	raw_vector = Vector2.ZERO
	_reset_to_rest()
	stick_released.emit()


func _rest_position() -> Vector2:
	return size * rest_position_ratio


func _reset_to_rest() -> void:
	_center = _rest_position()
	_knob = _center
	queue_redraw()


func _draw() -> void:
	var active := _touch_index != -1
	draw_circle(_center, base_radius, base_color)
	draw_arc(_center, base_radius, 0.0, TAU, 48, ring_color, 3.0, true)
	if show_fire_ring:
		draw_arc(_center, base_radius * fire_threshold, 0.0, TAU, 40, Color(fire_color, 0.35), 2.0, true)
	var color := fire_color if is_past_fire_threshold() else knob_color
	draw_circle(_knob, knob_radius * (1.1 if active else 1.0), color)
