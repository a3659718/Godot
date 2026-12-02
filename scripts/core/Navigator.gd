class_name Navigator
extends RefCounted
## Steering helper: walks straight when the way is clear, otherwise follows an A* path on the
## level's navigation grid (LevelBuilder.find_path). Used by the enemy AI and the test autopilot.

const REPATH_TIME := 0.6
const WAYPOINT_RADIUS := 0.35

var builder: LevelBuilder
var _path: PackedVector3Array = PackedVector3Array()
var _index: int = 0
var _goal: Vector3 = Vector3.INF
var _repath_t: float = 0.0
var _ray: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.new()


func _init(level_builder: LevelBuilder) -> void:
	builder = level_builder
	_ray.collision_mask = Soldier.LAYER_WORLD


## Returns a unit XZ direction toward `to` (or ZERO when already there).
func steer(body: Node3D, to: Vector3, delta: float) -> Vector3:
	var from := body.global_position
	var flat := Vector3(to.x - from.x, 0, to.z - from.z)
	if flat.length() < 0.15:
		return Vector3.ZERO
	if builder == null or _clear(body, from, to):
		_path.clear()
		return flat.normalized()
	_repath_t -= delta
	if _path.is_empty() or _repath_t <= 0.0 or _goal.distance_to(to) > 1.0:
		_repath_t = REPATH_TIME
		_goal = to
		_path = builder.find_path(from, to)
		_index = 0
	while _index < _path.size() and Vector2(_path[_index].x - from.x, _path[_index].z - from.z).length() < WAYPOINT_RADIUS:
		_index += 1
	# Skip ahead to the furthest waypoint we can already walk to in a straight line.
	while _index + 1 < _path.size() and _clear(body, from, _path[_index + 1]):
		_index += 1
	if _index >= _path.size():
		return flat.normalized()
	var w := _path[_index]
	var d := Vector3(w.x - from.x, 0, w.z - from.z)
	return d.normalized() if d.length() > 0.01 else flat.normalized()


## Straight walk check: two rays at knee height, offset by the body radius on each side.
func _clear(body: Node3D, from: Vector3, to: Vector3) -> bool:
	var space := body.get_world_3d().direct_space_state
	var dir := Vector3(to.x - from.x, 0, to.z - from.z)
	if dir.length() < 0.01:
		return true
	var side := Vector3(-dir.z, 0, dir.x).normalized() * 0.3
	for off in [side, -side]:
		_ray.from = from + off + Vector3(0, 0.4, 0)
		_ray.to = Vector3(to.x, from.y, to.z) + off + Vector3(0, 0.4, 0)
		if not space.intersect_ray(_ray).is_empty():
			return false
	return true
