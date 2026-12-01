class_name EnemyAI
extends CharacterBody3D
## Tactical enemy driven by a finite state machine: PATROL -> TAKE_COVER <-> AIM_AND_FIRE.
##
## Cover rules (matches the BulletPool / scene setup):
##   - Bullets fly flat at chest height (~1.3m). Seats are waist-high (1.0m) so they do NOT stop bullets.
##   - A crouched enemy (capsule shrinks to 0.9m) is below the bullet line -> safe.
##   - So "cover" = crouching at a cover point that has a seat between it and the threat.
##     If the player flanks (seat no longer between them), the cover becomes invalid and the AI relocates.
##   - To shoot, the enemy must stand up (peek), which exposes it.
##
## Perception:
##   - Throttled (every `perception_interval`) and staggered per enemy to spread the CPU cost.
##   - Line of sight via the SightRay RayCast3D (force-updated on demand, disabled otherwise).
##   - Detection range shrinks with tunnel darkness, UNLESS this enemy stands in the player's
##     flashlight cone or the player just fired (muzzle flash reveals them).

signal died(enemy: EnemyAI)

enum State { PATROL, TAKE_COVER, AIM_AND_FIRE }

@export var max_health: int = 75
@export var patrol_speed: float = 1.6
@export var run_speed: float = 4.2
@export var patrol_distance: float = 3.0
@export var patrol_pause: float = 1.2

@export_group("Perception")
@export var day_detection_range: float = 16.0
@export var dark_detection_range: float = 3.5
@export var view_angle_degrees: float = 140.0
@export var perception_interval: float = 0.15
@export var lose_target_time: float = 3.5
@export var callout_radius: float = 9.0

@export_group("Cover")
@export var cover_search_radius: float = 10.0
@export var min_cover_distance_to_threat: float = 3.0
@export var hide_time_range: Vector2 = Vector2(1.0, 2.2)
@export var stand_height: float = 1.7
@export var crouch_height: float = 0.9

@export_group("Combat")
@export var aim_time: float = 0.45
@export var burst_count: int = 3
@export var burst_interval: float = 0.14
@export var bullet_speed: float = 28.0
@export var bullet_damage: int = 10
@export var spread_degrees: float = 5.0
@export var dark_spread_bonus: float = 7.0

@onready var sight_ray: RayCast3D = $SightRay
@onready var aim_pivot: Node3D = $AimPivot
@onready var muzzle: Marker3D = $AimPivot/Gun/Muzzle
@onready var body_mesh: MeshInstance3D = $Body
@onready var collision: CollisionShape3D = $CollisionShape3D

var state: State = State.PATROL
var health: int = 0

var _player: Player
var _tunnel: TunnelCycleManager
var _pool: BulletPool
var _capsule: CapsuleShape3D
var _cover_query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.new()
var _gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity")

var _time: float = 0.0
var _dead: bool = false
var _perception_timer: float = 0.0
var _can_see_player: bool = false
var _last_seen_time: float = -1000.0
var _last_known_pos: Vector3 = Vector3.ZERO

var _spawn_pos: Vector3
var _patrol_dir: float = 1.0
var _patrol_wait: float = 0.0

var _cover_marker: Node3D
var _cover_pos: Vector3
var _at_cover: bool = false
var _stuck_timer: float = 0.0

var _state_timer: float = 0.0
var _shots_left: int = 0
var _crouch_amount: float = 0.0
var _crouch_tween: Tween
var _hit_flash_timer: float = 0.0
var _cos_half_fov: float = 0.0

static var _hit_material: StandardMaterial3D


func _ready() -> void:
	health = max_health
	_spawn_pos = global_position
	_cos_half_fov = cos(deg_to_rad(view_angle_degrees * 0.5))
	_perception_timer = randf() * perception_interval  # stagger across enemies
	_patrol_dir = 1.0 if randf() < 0.5 else -1.0
	# Each enemy needs its own capsule because crouching resizes it.
	_capsule = (collision.shape as CapsuleShape3D).duplicate()
	collision.shape = _capsule
	_cover_query.collision_mask = BulletPool.LAYER_WORLD
	if _hit_material == null:
		_hit_material = StandardMaterial3D.new()
		_hit_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_hit_material.albedo_color = Color(1, 1, 1)
	var tree := get_tree()
	_player = tree.get_first_node_in_group("player") as Player
	_tunnel = tree.get_first_node_in_group("tunnel_cycle") as TunnelCycleManager
	_pool = tree.get_first_node_in_group("bullet_pool") as BulletPool


func _physics_process(delta: float) -> void:
	if _dead:
		return
	_time += delta

	_perception_timer -= delta
	if _perception_timer <= 0.0:
		_perception_timer = perception_interval
		_update_perception()

	match state:
		State.PATROL:
			_state_patrol(delta)
		State.TAKE_COVER:
			_state_take_cover(delta)
		State.AIM_AND_FIRE:
			_state_aim_and_fire(delta)

	if is_on_floor():
		velocity.y = 0.0
	else:
		velocity.y -= _gravity * delta
	move_and_slide()

	if _hit_flash_timer > 0.0:
		_hit_flash_timer -= delta
		if _hit_flash_timer <= 0.0:
			body_mesh.material_override = null


# ================================================================ STATES

func _state_patrol(delta: float) -> void:
	if _can_see_player:
		_alert()
		return
	if _patrol_wait > 0.0:
		_patrol_wait -= delta
		_stop()
		return
	var target := _spawn_pos + Vector3(0.0, 0.0, patrol_distance * _patrol_dir)
	var dist := _move_towards(target, patrol_speed, delta)
	_face_direction(Vector3(velocity.x, 0.0, velocity.z), delta, 6.0)
	if dist < 0.2 or _is_stuck(delta):
		_patrol_dir = -_patrol_dir
		_patrol_wait = patrol_pause
		_stuck_timer = 0.0


func _state_take_cover(delta: float) -> void:
	var threat := _threat_position()
	if not _at_cover:
		var dist := _move_towards(_cover_pos, run_speed, delta)
		_face_towards(threat, delta, 8.0)
		if dist < 0.25:
			_at_cover = true
			_stop()
			_set_crouch(true)
			_state_timer = randf_range(hide_time_range.x, hide_time_range.y)
		elif _is_stuck(delta):
			# Path blocked (no navmesh in this prototype): fight from where we are.
			_release_cover()
			_enter_aim_and_fire()
		return

	_stop()
	_face_towards(threat, delta, 8.0)
	_state_timer -= delta
	if _state_timer > 0.0:
		return
	if not _can_see_player and _time - _last_seen_time > lose_target_time * 2.5:
		_enter_patrol()
	elif not _is_cover_valid(_cover_pos, threat):
		_release_cover()  # flanked -> relocate
		_enter_take_cover()
	else:
		_enter_aim_and_fire()  # peek and shoot


func _state_aim_and_fire(delta: float) -> void:
	_stop()
	var target := _threat_position()
	_face_towards(target, delta, 12.0)
	_state_timer -= delta
	if _state_timer > 0.0:
		return

	if _shots_left > 0:
		# Only fire at a visible (or just-lost) target; otherwise hold fire.
		if _can_see_player or _time - _last_seen_time < 0.6:
			_fire_at(target)
		_shots_left -= 1
		_state_timer = burst_interval
		return

	# Burst finished.
	if not _can_see_player and _time - _last_seen_time > lose_target_time:
		_enter_patrol()
	elif _cover_marker and _is_cover_valid(_cover_pos, target):
		_enter_take_cover()  # duck back behind the same seat
	elif _find_cover():
		_enter_take_cover()
	else:
		# No cover anywhere: keep shooting in the open after a short re-aim.
		_shots_left = burst_count
		_state_timer = aim_time * 1.5


# ================================================================ TRANSITIONS

func _enter_patrol() -> void:
	_release_cover()
	_set_crouch(false)
	_spawn_pos = global_position  # patrol around where we lost the player
	_patrol_wait = patrol_pause
	state = State.PATROL


func _enter_take_cover() -> void:
	if _cover_marker == null and not _find_cover():
		_enter_aim_and_fire()
		return
	state = State.TAKE_COVER
	_at_cover = global_position.distance_to(_cover_pos) < 0.25
	_stuck_timer = 0.0
	if _at_cover:
		_set_crouch(true)
		_state_timer = randf_range(hide_time_range.x, hide_time_range.y)
	else:
		_set_crouch(false)


func _enter_aim_and_fire() -> void:
	state = State.AIM_AND_FIRE
	_set_crouch(false)
	_state_timer = aim_time
	_shots_left = burst_count


func _alert() -> void:
	_enter_take_cover()
	# Call out the player's position to nearby squad mates.
	for node in get_tree().get_nodes_in_group("enemies"):
		if node == self:
			continue
		var ally := node as EnemyAI
		if ally and global_position.distance_to(ally.global_position) <= callout_radius:
			ally.receive_callout(_last_known_pos)


func receive_callout(position_hint: Vector3) -> void:
	if _dead or state != State.PATROL:
		return
	_last_known_pos = position_hint
	_last_seen_time = _time
	_enter_take_cover()


# ================================================================ PERCEPTION

func _update_perception() -> void:
	_can_see_player = false
	if _player == null or _player.is_dead:
		return
	var to_player := _player.global_position - global_position
	to_player.y = 0.0
	var dist := to_player.length()
	if dist > _effective_detection_range():
		return
	# Field of view only matters while unaware; alerted enemies track 360 degrees.
	if state == State.PATROL and dist > 1.5:
		var yaw := aim_pivot.rotation.y
		var forward := Vector3(-sin(yaw), 0.0, -cos(yaw))
		if forward.dot(to_player / dist) < _cos_half_fov:
			return
	if not _has_line_of_sight():
		return
	_can_see_player = true
	_last_seen_time = _time
	_last_known_pos = _player.global_position

	# While crouched, re-check that our cover still protects us (player may be flanking).
	if state == State.TAKE_COVER and _at_cover and not _is_cover_valid(_cover_pos, _last_known_pos):
		_state_timer = 0.0


func _effective_detection_range() -> float:
	var dark := _tunnel.darkness if _tunnel else 0.0
	if dark <= 0.01:
		return day_detection_range
	var chest := global_position + Vector3(0.0, 1.2, 0.0)
	if _player.is_revealed() or _player.is_point_illuminated(chest):
		return day_detection_range  # lit by the flashlight / saw the muzzle flash
	return lerpf(day_detection_range, dark_detection_range, dark)


func _has_line_of_sight() -> bool:
	sight_ray.target_position = sight_ray.to_local(_player.get_aim_point())
	sight_ray.force_raycast_update()
	return sight_ray.is_colliding() and sight_ray.get_collider() == _player


func _threat_position() -> Vector3:
	if _can_see_player and _player:
		return _player.global_position
	return _last_known_pos


# ================================================================ COVER

func _find_cover() -> bool:
	var threat := _threat_position()
	var best: Node3D = null
	var best_score := INF
	for node in get_tree().get_nodes_in_group("cover_point"):
		var marker := node as Node3D
		if marker.has_meta("occupant"):
			var occupant: Variant = marker.get_meta("occupant")
			if occupant != self and is_instance_valid(occupant):
				continue
		var p := marker.global_position
		var d := p.distance_to(global_position)
		if d > cover_search_radius or p.distance_to(threat) < min_cover_distance_to_threat:
			continue
		if not _is_cover_valid(p, threat):
			continue
		# Prefer close cover; slightly prefer cover that is not right next to the player.
		var score := d - 0.1 * p.distance_to(threat)
		if score < best_score:
			best_score = score
			best = marker
	if best == null:
		return false
	_release_cover()
	_cover_marker = best
	_cover_pos = Vector3(best.global_position.x, global_position.y, best.global_position.z)
	best.set_meta("occupant", self)
	return true


## A cover point is valid if world geometry (a seat) sits between it and the threat, close to the point.
func _is_cover_valid(point: Vector3, threat: Vector3) -> bool:
	_cover_query.from = Vector3(point.x, 0.5, point.z)
	_cover_query.to = Vector3(threat.x, 0.5, threat.z)
	var hit := get_world_3d().direct_space_state.intersect_ray(_cover_query)
	if hit.is_empty():
		return false
	var hit_pos: Vector3 = hit["position"]
	return _cover_query.from.distance_to(hit_pos) < 2.0


func _release_cover() -> void:
	if _cover_marker and is_instance_valid(_cover_marker) and _cover_marker.has_meta("occupant") \
			and _cover_marker.get_meta("occupant") == self:
		_cover_marker.remove_meta("occupant")
	_cover_marker = null
	_at_cover = false


# ================================================================ COMBAT

func _fire_at(target: Vector3) -> void:
	if _pool == null:
		return
	var origin := muzzle.global_position
	var dir := target - origin
	dir.y = 0.0
	if dir.length_squared() < 0.0001:
		return
	var spread := spread_degrees
	if _tunnel and not (_player.is_revealed() or _player.is_point_illuminated(global_position)):
		spread += dark_spread_bonus * _tunnel.darkness
	dir = dir.normalized().rotated(Vector3.UP, deg_to_rad(randf_range(-spread, spread)))
	_pool.fire(origin, dir, bullet_speed, bullet_damage, BulletPool.Team.ENEMY)


func take_damage(amount: int, _hit_direction: Vector3 = Vector3.ZERO) -> void:
	if _dead:
		return
	health -= amount
	body_mesh.material_override = _hit_material
	_hit_flash_timer = 0.08
	if health <= 0:
		_die()
		return
	if _player:
		_last_known_pos = _player.global_position  # shots reveal where the shooter is
		_last_seen_time = _time
	match state:
		State.PATROL:
			_alert()
		State.AIM_AND_FIRE:
			if _cover_marker:
				_enter_take_cover()


func _die() -> void:
	_dead = true
	_release_cover()
	remove_from_group("enemies")
	collision_layer = 0
	collision_mask = 0
	velocity = Vector3.ZERO
	aim_pivot.visible = false
	body_mesh.material_override = null
	var t := create_tween()
	t.tween_property(self, "rotation_degrees:x", 90.0, 0.35).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	t.tween_property(self, "position:y", position.y + 0.2, 0.1)
	died.emit(self)


# ================================================================ MOVEMENT HELPERS

## Sets horizontal velocity toward a point; returns the remaining flat distance.
func _move_towards(target: Vector3, speed: float, delta: float) -> float:
	var to := target - global_position
	to.y = 0.0
	var dist := to.length()
	if dist > 0.05:
		var step := minf(speed, dist / delta)
		velocity.x = to.x / dist * step
		velocity.z = to.z / dist * step
	else:
		_stop()
	return dist


func _stop() -> void:
	velocity.x = 0.0
	velocity.z = 0.0


func _is_stuck(delta: float) -> bool:
	var wanted := Vector2(velocity.x, velocity.z).length()
	var actual := get_real_velocity()
	if wanted > 0.5 and Vector2(actual.x, actual.z).length() < wanted * 0.25:
		_stuck_timer += delta
	else:
		_stuck_timer = 0.0
	return _stuck_timer > 1.0


func _face_towards(point: Vector3, delta: float, speed: float) -> void:
	_face_direction(point - global_position, delta, speed)


func _face_direction(dir: Vector3, delta: float, speed: float) -> void:
	dir.y = 0.0
	if dir.length_squared() < 0.0001:
		return
	var yaw := atan2(-dir.x, -dir.z)
	aim_pivot.rotation.y = lerp_angle(aim_pivot.rotation.y, yaw, 1.0 - exp(-speed * delta))


func _set_crouch(crouched: bool) -> void:
	var target := 1.0 if crouched else 0.0
	if is_equal_approx(_crouch_amount, target):
		return
	if _crouch_tween:
		_crouch_tween.kill()
	_crouch_tween = create_tween().set_process_mode(Tween.TWEEN_PROCESS_PHYSICS)
	_crouch_tween.tween_method(_apply_crouch, _crouch_amount, target, 0.15)


func _apply_crouch(amount: float) -> void:
	_crouch_amount = amount
	var h := lerpf(stand_height, crouch_height, amount)
	_capsule.height = h
	collision.position.y = h * 0.5
	body_mesh.scale.y = h / stand_height
	body_mesh.position.y = h * 0.5
	aim_pivot.position.y = lerpf(1.3, 0.7, amount)
