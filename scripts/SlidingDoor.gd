class_name SlidingDoor
extends Node3D
## Automatic sliding door. The panel is an AnimatableBody3D on the World layer, so a closed door
## blocks movement, bullets and AI line of sight. Opens while any player/enemy is in the trigger.

@export var door_width: float = 1.4
@export var door_height: float = 2.2
@export var thickness: float = 0.12
@export var open_time: float = 0.35
@export var trigger_depth: float = 2.2
@export var door_material: Material

var _panel: AnimatableBody3D
var _bodies_inside: int = 0
var _tween: Tween


func _ready() -> void:
	_panel = AnimatableBody3D.new()
	_panel.collision_layer = BulletPool.LAYER_WORLD
	_panel.collision_mask = 0
	_panel.sync_to_physics = true
	add_child(_panel)

	var size := Vector3(door_width, door_height, thickness)
	var shape := BoxShape3D.new()
	shape.size = size
	var cs := CollisionShape3D.new()
	cs.shape = shape
	cs.position.y = door_height * 0.5
	_panel.add_child(cs)

	var mesh := BoxMesh.new()
	mesh.size = size
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = door_material
	mi.position.y = door_height * 0.5
	_panel.add_child(mi)

	var area := Area3D.new()
	area.collision_layer = 0
	area.collision_mask = BulletPool.LAYER_PLAYER | BulletPool.LAYER_ENEMY
	area.monitorable = false
	var trigger_shape := BoxShape3D.new()
	trigger_shape.size = Vector3(door_width + 0.6, 2.0, trigger_depth * 2.0)
	var trigger := CollisionShape3D.new()
	trigger.shape = trigger_shape
	trigger.position.y = 1.0
	area.add_child(trigger)
	add_child(area)
	area.body_entered.connect(_on_body_entered)
	area.body_exited.connect(_on_body_exited)


func _on_body_entered(_body: Node3D) -> void:
	_bodies_inside += 1
	if _bodies_inside == 1:
		_slide_to(door_width)


func _on_body_exited(_body: Node3D) -> void:
	_bodies_inside = maxi(_bodies_inside - 1, 0)
	if _bodies_inside == 0:
		_slide_to(0.0)


func _slide_to(x: float) -> void:
	if _tween:
		_tween.kill()
	_tween = create_tween().set_process_mode(Tween.TWEEN_PROCESS_PHYSICS)
	_tween.tween_property(_panel, "position:x", x, open_time).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
