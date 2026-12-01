class_name CameraRig
extends Node3D
## Fixed-angle 2.5D camera. The rig is the focus point; the Camera3D child sits at `camera_offset`
## looking at it. The rig follows the target along the car's Z axis (X is mostly locked to the car
## center), adds a subtle train sway and supports damage shake via h/v_offset (no extra transforms).

@export var target_path: NodePath
@export var camera_offset: Vector3 = Vector3(8.5, 12.5, 0.0)
@export var follow_speed: float = 5.0
## 0 = camera locked to the car's center line, 1 = fully follows the target's X.
@export_range(0.0, 1.0) var lateral_follow: float = 0.2
@export var car_center_x: float = 0.0
@export var z_limits: Vector2 = Vector2(-15.0, 15.0)
@export var sway_degrees: float = 0.35
@export var sway_frequency: float = 0.9
@export var shake_decay: float = 4.0
@export var max_shake_offset: float = 0.35

@onready var camera: Camera3D = $Camera3D

var _target: Node3D
var _time: float = 0.0
var _shake: float = 0.0


func _ready() -> void:
	_target = get_node_or_null(target_path) as Node3D
	if _target == null:
		_target = get_tree().get_first_node_in_group("player") as Node3D
	camera.transform = Transform3D(Basis.looking_at(-camera_offset, Vector3.UP), camera_offset)
	if _target:
		global_position = _desired_position()


func add_shake(amount: float) -> void:
	_shake = minf(_shake + amount, 1.0)


func _desired_position() -> Vector3:
	var p := _target.global_position
	return Vector3(lerpf(car_center_x, p.x, lateral_follow), 0.0, clampf(p.z, z_limits.x, z_limits.y))


func _process(delta: float) -> void:
	if _target == null:
		return
	global_position = global_position.lerp(_desired_position(), 1.0 - exp(-follow_speed * delta))

	_time += delta
	rotation.z = deg_to_rad(sway_degrees) * sin(_time * TAU * sway_frequency)

	if _shake > 0.0:
		_shake = maxf(_shake - shake_decay * delta, 0.0)
		var s := _shake * _shake * max_shake_offset
		camera.h_offset = randf_range(-s, s)
		camera.v_offset = randf_range(-s, s)
