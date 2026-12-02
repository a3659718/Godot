class_name CameraRig
extends Node3D
## Fixed-angle 2.5D camera. The rig is the focus point; the Camera3D child sits at `camera_offset`
## looking at it. Follows one or more targets along the car's Z axis (local versus frames both
## players and zooms out when they split up), adds subtle train sway and damage shake.

@export var camera_offset: Vector3 = Vector3(8.0, 12.0, 0.0)
@export var follow_speed: float = 5.0
@export_range(0.0, 1.0) var lateral_follow: float = 0.15
@export var sway_degrees: float = 0.35
@export var sway_frequency: float = 0.9
@export var shake_decay: float = 4.0
@export var max_shake_offset: float = 0.35
@export var max_zoom: float = 1.6

var targets: Array[Node3D] = []
var z_limits: Vector2 = Vector2(-15.0, 15.0)
var x_limits: Vector2 = Vector2(-50.0, 50.0)
var camera: Camera3D

var _time: float = 0.0
var _shake: float = 0.0
var _zoom: float = 1.0


func _ready() -> void:
	add_to_group("camera_rig")
	camera = Camera3D.new()
	camera.fov = 50.0
	camera.far = 140.0
	camera.current = true
	add_child(camera)
	_apply_zoom(1.0)


func set_targets(list: Array[Node3D]) -> void:
	targets = list
	if not targets.is_empty():
		global_position = _desired_position()


func add_shake(amount: float) -> void:
	_shake = minf(_shake + amount, 1.0)


## Re-applies camera_offset after it was changed at runtime.
func refresh_offset() -> void:
	_apply_zoom(_zoom)


func _apply_zoom(z: float) -> void:
	_zoom = z
	var off := camera_offset * z
	camera.transform = Transform3D(Basis.looking_at(-off, Vector3.UP), off)


func _desired_position() -> Vector3:
	var count := 0
	var sum := Vector3.ZERO
	for t in targets:
		if is_instance_valid(t) and t.is_inside_tree():
			sum += t.global_position
			count += 1
	if count == 0:
		return global_position
	var c := sum / float(count)
	return Vector3(clampf(c.x * lateral_follow, x_limits.x, x_limits.y), 0.0, clampf(c.z, z_limits.x, z_limits.y))


func _spread() -> float:
	var min_z := INF
	var max_z := -INF
	for t in targets:
		if is_instance_valid(t) and t.is_inside_tree():
			min_z = minf(min_z, t.global_position.z)
			max_z = maxf(max_z, t.global_position.z)
	return 0.0 if min_z == INF else max_z - min_z


func _process(delta: float) -> void:
	if targets.is_empty():
		return
	var w := 1.0 - exp(-follow_speed * delta)
	global_position = global_position.lerp(_desired_position(), w)
	if targets.size() > 1:
		var want := clampf(1.0 + maxf(_spread() - 12.0, 0.0) / 22.0, 1.0, max_zoom)
		if absf(want - _zoom) > 0.002:
			_apply_zoom(lerpf(_zoom, want, w))
	_time += delta
	rotation.z = deg_to_rad(sway_degrees) * sin(_time * TAU * sway_frequency)
	if _shake > 0.0:
		_shake = maxf(_shake - shake_decay * delta, 0.0)
		var s := _shake * _shake * max_shake_offset
		camera.h_offset = randf_range(-s, s)
		camera.v_offset = randf_range(-s, s)
	elif camera.h_offset != 0.0:
		camera.h_offset = 0.0
		camera.v_offset = 0.0
