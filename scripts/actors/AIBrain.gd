class_name AIBrain
extends Node
## Enemy AI: a finite state machine that drives its Soldier through `intent`.
##   PATROL      - walk back and forth, limited field of view
##   TAKE_COVER  - run to a cover point that puts a crate/seat between us and the threat, wait
##   ATTACK      - aim (reaction delay), fire a burst; with no line of sight, advance/peek until we see
##                 the target again; heavies lob grenades at targets hiding behind cover
## Perception is throttled + staggered; line of sight uses a RayCast3D that is only force-updated
## on demand. In tunnels the detection range drops sharply unless this enemy stands in a player's
## flashlight cone or the player just fired (muzzle flash).

enum State { PATROL, TAKE_COVER, ATTACK }

var soldier: Soldier
var state: State = State.PATROL

var aim_time: float = 0.5
var day_range: float = 16.0
var dark_range: float = 3.5
var view_cos: float = cos(deg_to_rad(70.0))
var perception_interval: float = 0.15
var lose_target_time: float = 4.0
var cover_search_radius: float = 10.0
var hide_time: Vector2 = Vector2(0.8, 1.8)
var patrol_distance: float = 3.0
var callout_radius: float = 9.0
## Practice bots: roam toward the nearest opponent (or a useful item) instead of patrolling.
var hunt: bool = false
## Extra aim error in degrees (difficulty).
var extra_spread: float = 0.0
var _hunt_goal: Vector3 = Vector3.INF
var _hunt_t: float = 0.0

var _ray: RayCast3D
var _cover_query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.new()
var _tunnel: TunnelCycleManager
var _target: Soldier
var _can_see: bool = false
var _time: float = 0.0
var _last_seen: float = -1000.0
var _last_known: Vector3 = Vector3.ZERO
var _perception_t: float = 0.0
var _spawn: Vector3
var _patrol_dir: float = 1.0
var _patrol_wait: float = 0.0
var _cover_marker: Node3D
var _cover_pos: Vector3
var _at_cover: bool = false
var _state_t: float = 0.0
var _burst_t: float = 0.0
var _aiming: bool = false
var _stuck_t: float = 0.0
var _grenade_cd: float = 4.0
var _jitter: float = 0.0
var _nav: Navigator


func _ready() -> void:
	add_to_group("ai_brains")
	process_physics_priority = -10
	_spawn = soldier.global_position
	_perception_t = randf() * perception_interval
	_patrol_dir = 1.0 if randf() < 0.5 else -1.0
	_ray = RayCast3D.new()
	_ray.enabled = false
	_ray.position = Vector3(0, 1.5, 0)
	_ray.collision_mask = Soldier.LAYER_WORLD | Soldier.LAYER_PLAYERS
	soldier.add_child.call_deferred(_ray)
	_cover_query.collision_mask = Soldier.LAYER_WORLD
	_tunnel = get_tree().get_first_node_in_group("tunnel_cycle") as TunnelCycleManager
	var lb := get_tree().get_first_node_in_group("level_builder") as LevelBuilder
	if lb:
		_nav = Navigator.new(lb)
	soldier.damaged.connect(_on_damaged)
	soldier.died.connect(func(_s: Soldier, _k: int) -> void: _release_cover())


func _physics_process(delta: float) -> void:
	if soldier == null or soldier.is_dead or not _ray.is_inside_tree():
		return
	_time += delta
	_grenade_cd = maxf(_grenade_cd - delta, 0.0)
	_perception_t -= delta
	if _perception_t <= 0.0:
		_perception_t = perception_interval
		_perceive()
	var i := soldier.intent
	i.fire = false
	i.aim = Vector3.ZERO
	i.move = Vector3.ZERO
	match state:
		State.PATROL:
			_patrol(delta)
		State.TAKE_COVER:
			_take_cover(delta)
		State.ATTACK:
			_attack(delta)


# ================================================================ states

func _patrol(delta: float) -> void:
	if _can_see:
		_alert()
		return
	if hunt:
		_hunt(delta)
		return
	if _patrol_wait > 0.0:
		_patrol_wait -= delta
		return
	var target := _spawn + Vector3(0, 0, patrol_distance * _patrol_dir)
	var dist := _move_to(target, 0.4)
	if dist < 0.3 or _stuck(delta):
		_patrol_dir = -_patrol_dir
		_patrol_wait = 1.2
		_stuck_t = 0.0


func _take_cover(delta: float) -> void:
	var threat := _threat_pos()
	if not _at_cover:
		var dist := _move_to(_cover_pos, 1.0)
		soldier.intent.aim = _flat(threat - soldier.global_position)
		if dist < 0.3:
			_at_cover = true
			_state_t = randf_range(hide_time.x, hide_time.y)
		elif _stuck(delta):
			_release_cover()
			_enter_attack()
		return
	soldier.intent.aim = _flat(threat - soldier.global_position)
	_state_t -= delta
	if _state_t > 0.0:
		return
	if not _can_see and _time - _last_seen > lose_target_time * 2.0:
		_enter_patrol()
	elif not _is_cover_valid(_cover_pos, threat):
		_release_cover()
		_enter_take_cover()
	else:
		_enter_attack()


func _attack(delta: float) -> void:
	var threat := _threat_pos()
	var to := _flat(threat - soldier.global_position)
	if _can_see:
		soldier.intent.aim = to.rotated(Vector3.UP, _jitter)
		if not _aiming:
			_aiming = true
			_state_t = aim_time
			_jitter = deg_to_rad(randf_range(-1.0, 1.0) * _dark_spread())
		_state_t -= delta
		if _state_t > 0.0:
			return
		if _burst_t > 0.0:
			_burst_t -= delta
			soldier.intent.fire = true
			if soldier.current_mag() == 0:
				_burst_t = 0.0
			return
		# Burst done: duck back to cover, or start another burst.
		_aiming = false
		_burst_t = _burst_duration()
		if _cover_marker and _is_cover_valid(_cover_pos, threat):
			_enter_take_cover()
		elif _find_cover():
			_enter_take_cover()
		return
	# No line of sight: peek / advance toward the last known position.
	_aiming = false
	soldier.intent.aim = to
	if _time - _last_seen > lose_target_time:
		_enter_patrol()
		return
	if soldier.grenades > 0 and _grenade_cd <= 0.0 and _time - _last_seen > 1.2:
		var d := soldier.global_position.distance_to(_last_known)
		if d > 4.0 and d < 11.0:
			soldier.intent.grenade = true
			_grenade_cd = 7.0
			return
	if soldier.global_position.distance_to(_last_known) > 1.0:
		_move_to(_last_known, 0.7)


## Practice bots: head for a pickup when hurt or out of ammo, otherwise for the nearest opponent.
func _hunt(delta: float) -> void:
	_hunt_t -= delta
	if _hunt_t <= 0.0 or _hunt_goal == Vector3.INF:
		_hunt_t = 1.0
		_hunt_goal = _pick_hunt_goal()
	if _hunt_goal == Vector3.INF:
		return
	if _move_to(_hunt_goal, 0.85) < 0.6:
		_hunt_t = 0.0


func _pick_hunt_goal() -> Vector3:
	var me := soldier.global_position
	var want_item := soldier.health < soldier.max_health * 0.45 or (soldier.current_reserve() == 0 and soldier.current_mag() < 3)
	if want_item or randf() < 0.25:
		var best := Vector3.INF
		var bd := 14.0
		for node in get_tree().get_nodes_in_group("pickups"):
			var p := node as Pickup
			if p == null or not p.active:
				continue
			if want_item and p.pickup_type != "medkit" and p.pickup_type != "ammo" and p.pickup_type != "armor":
				continue
			var d := me.distance_to(p.global_position)
			if d < bd:
				bd = d
				best = p.global_position
		if best != Vector3.INF:
			return best
	var target := Vector3.INF
	var td := INF
	for node in get_tree().get_nodes_in_group("soldiers"):
		var s := node as Soldier
		if s == null or s.is_dead or s.team == soldier.team:
			continue
		var d := me.distance_to(s.global_position)
		if d < td:
			td = d
			target = s.global_position
	return target


# ================================================================ transitions

func _enter_patrol() -> void:
	_release_cover()
	_spawn = soldier.global_position
	_patrol_wait = 1.0
	_aiming = false
	state = State.PATROL


func _enter_take_cover() -> void:
	if _cover_marker == null and not _find_cover():
		_enter_attack()
		return
	state = State.TAKE_COVER
	_at_cover = soldier.global_position.distance_to(_cover_pos) < 0.3
	_state_t = randf_range(hide_time.x, hide_time.y)
	_stuck_t = 0.0


func _enter_attack() -> void:
	state = State.ATTACK
	_aiming = false
	_burst_t = _burst_duration()


func _alert() -> void:
	_enter_take_cover()
	for node in get_tree().get_nodes_in_group("ai_brains"):
		var b := node as AIBrain
		if b and b != self and b.soldier and not b.soldier.is_dead and b.soldier.team == soldier.team \
				and b.soldier.global_position.distance_to(soldier.global_position) <= callout_radius:
			b.receive_callout(_last_known)


func receive_callout(pos: Vector3) -> void:
	if state != State.PATROL:
		return
	_last_known = pos
	_last_seen = _time
	_enter_take_cover()


func _on_damaged(_s: Soldier, _amount: int, attacker_id: int) -> void:
	for node in get_tree().get_nodes_in_group("soldiers"):
		var s := node as Soldier
		if s and s.soldier_id == attacker_id:
			_last_known = s.global_position
			_last_seen = _time
			_target = s
	if state == State.PATROL:
		_alert()
	elif state == State.ATTACK and _cover_marker and not _aiming:
		_enter_take_cover()


func _burst_duration() -> float:
	var def := soldier.current_def()
	var shots := 1
	match soldier.current_weapon_index():
		WeaponDB.PISTOL:
			shots = 3
		WeaponDB.SMG:
			shots = 6
	return (shots - 0.5) / float(def["rate"])


# ================================================================ perception

func _perceive() -> void:
	_can_see = false
	var best: Soldier = null
	var best_d := INF
	for node in get_tree().get_nodes_in_group("soldiers"):
		var s := node as Soldier
		if s == null or s.is_dead or s.team == soldier.team:
			continue
		var to := s.global_position - soldier.global_position
		to.y = 0.0
		var d := to.length()
		if d > _detection_range(s) or d >= best_d:
			continue
		if state == State.PATROL and d > 1.5:
			if soldier.aim_direction().dot(to / maxf(d, 0.001)) < view_cos:
				continue
		if not _line_of_sight(s):
			continue
		best = s
		best_d = d
	if best:
		_target = best
		_can_see = true
		_last_seen = _time
		_last_known = best.global_position
		if state == State.TAKE_COVER and _at_cover and not _is_cover_valid(_cover_pos, _last_known):
			_state_t = 0.0  # flanked: react on the next tick


func _detection_range(s: Soldier) -> float:
	var dark := _tunnel.darkness if _tunnel else 0.0
	if dark <= 0.01:
		return day_range
	if s.is_revealed() or s.is_point_illuminated(soldier.global_position + Vector3(0, 1, 0)):
		return day_range
	return lerpf(day_range, dark_range, dark)


func _dark_spread() -> float:
	var dark := _tunnel.darkness if _tunnel else 0.0
	if _target and (_target.is_revealed() or _target.is_point_illuminated(soldier.global_position)):
		return 2.0 + extra_spread
	return 2.0 + extra_spread + 8.0 * dark


func _line_of_sight(s: Soldier) -> bool:
	_ray.target_position = _ray.to_local(s.get_aim_point() + Vector3(0, 0.2, 0))
	_ray.force_raycast_update()
	return _ray.is_colliding() and _ray.get_collider() == s


func _threat_pos() -> Vector3:
	if _can_see and _target and is_instance_valid(_target):
		return _target.global_position
	return _last_known


# ================================================================ cover

func _find_cover() -> bool:
	var threat := _threat_pos()
	var best: Node3D = null
	var best_score := INF
	for node in get_tree().get_nodes_in_group("cover_point"):
		var m := node as Node3D
		if m.has_meta("occupant"):
			var occ: Variant = m.get_meta("occupant")
			if occ != self and is_instance_valid(occ):
				continue
		var p := m.global_position
		var d := p.distance_to(soldier.global_position)
		if d > cover_search_radius or p.distance_to(threat) < 3.0:
			continue
		if not _is_cover_valid(p, threat):
			continue
		var score := d - 0.1 * p.distance_to(threat)
		if score < best_score:
			best_score = score
			best = m
	if best == null:
		return false
	_release_cover()
	_cover_marker = best
	_cover_pos = best.global_position
	best.set_meta("occupant", self)
	return true


## Valid if a bullet-stopping obstacle sits between the point and the threat, close to the point.
func _is_cover_valid(point: Vector3, threat: Vector3) -> bool:
	_cover_query.from = Vector3(point.x, Soldier.BULLET_HEIGHT, point.z)
	_cover_query.to = Vector3(threat.x, Soldier.BULLET_HEIGHT, threat.z)
	var hit := soldier.get_world_3d().direct_space_state.intersect_ray(_cover_query)
	if hit.is_empty():
		return false
	return _cover_query.from.distance_to(hit["position"]) < 2.2


func _release_cover() -> void:
	if _cover_marker and is_instance_valid(_cover_marker) and _cover_marker.has_meta("occupant") \
			and _cover_marker.get_meta("occupant") == self:
		_cover_marker.remove_meta("occupant")
	_cover_marker = null
	_at_cover = false


# ================================================================ movement helpers

func _move_to(target: Vector3, speed_ratio: float) -> float:
	var to := target - soldier.global_position
	to.y = 0.0
	var dist := to.length()
	if dist > 0.05:
		var dir: Vector3 = _nav.steer(soldier, target, get_physics_process_delta_time()) if _nav else to / dist
		soldier.intent.move = dir * minf(speed_ratio, dist)
	return dist


func _stuck(delta: float) -> bool:
	var wanted := soldier.intent.move.length() * soldier.move_speed
	var real := soldier.get_real_velocity()
	if wanted > 0.5 and Vector2(real.x, real.z).length() < wanted * 0.25:
		_stuck_t += delta
	else:
		_stuck_t = 0.0
	return _stuck_t > 1.0


func _flat(v: Vector3) -> Vector3:
	v.y = 0.0
	return v.normalized() if v.length_squared() > 0.0001 else Vector3.ZERO
