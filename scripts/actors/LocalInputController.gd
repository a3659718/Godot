class_name LocalInputController
extends Node
## Turns local devices into a Soldier.Intent every physics frame.
##
## Schemes:
##   SOLO       - campaign / online: touch twin-stick; WASD or arrow keys move, mouse aim + LMB fire,
##                keyboard-only fire with J / Ctrl / Enter (aim assist); gamepad twin-stick.
##   VERSUS_P1  - local versus, left player: WASD move, Space fire, Q grenade, Shift dash, E swap, R reload
##                (+ mouse aim if a mouse is used, + its own gamepad, + left touch half)
##   VERSUS_P2  - local versus, right player: arrows move, Enter/KP0 fire, Slash/KP1 grenade,
##                Period/KP2 dash, Comma/KP3 swap (+ its own gamepad, + right touch half)
## Keyboard-only / fire-button players get aim assist toward the nearest visible opponent.

enum Scheme { SOLO, VERSUS_P1, VERSUS_P2 }

const ASSIST_RANGE := 15.0
const ASSIST_COS := 0.45  # ~63 degrees each side

var soldier: Soldier
var scheme: Scheme = Scheme.SOLO
var joypad: int = -1
var touch: TouchControls
var use_mouse: bool = true
var camera: Camera3D

## Per-action press counters (grenade, dash, reload, swap). Sent to the server so a lost
## unreliable packet can never swallow a button press.
var action_counters: PackedInt32Array = PackedInt32Array([0, 0, 0, 0])
var input_seq: int = 0

var _prev_actions: int = 0
var _mouse_aim_t: float = 0.0
var _last_mouse: Vector2 = Vector2.ZERO
var _assist_target: Soldier
var _assist_timer: float = 0.0
var _los: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.new()


func _ready() -> void:
	process_physics_priority = -10  # run before the Soldier consumes the intent
	_los.collision_mask = Soldier.LAYER_WORLD


func _physics_process(delta: float) -> void:
	if soldier == null or not is_instance_valid(soldier):
		return
	if camera == null:
		camera = get_viewport().get_camera_3d()
	var i := soldier.intent
	var actions := 0
	if GameState.autopilot:
		actions = _autopilot(delta, i)
	else:
		var move := _read_move()
		var aim_res := _read_aim(delta)  # [aim_world, fire, wants_assist]
		i.move = _screen_to_world(move)
		i.aim = aim_res[0]
		i.fire = aim_res[1]
		if i.aim == Vector3.ZERO and (i.fire or aim_res[2]):
			i.aim = _assist_aim(delta, i.move)
		actions = _read_actions()
	var pressed := actions & ~_prev_actions
	_prev_actions = actions
	if pressed & 1:
		i.grenade = true
		action_counters[0] += 1
	if pressed & 2:
		i.dash = true
		action_counters[1] += 1
	if pressed & 4:
		i.reload = true
		action_counters[2] += 1
	if pressed & 8:
		i.swap = true
		action_counters[3] += 1
	input_seq += 1


# ------------------------------------------------------------------ autopilot (tests / demo)

var _ap_t: float = 0.0
var _ap_side: float = 1.0
var _ap_stuck: float = 0.0
var _ap_detour: float = 0.0
var _ap_nav: Navigator


## Simple bot used with `--autopilot`: hunt the nearest opponent, shoot when visible,
## strafe at close range, detour around obstacles, dash and throw grenades now and then.
func _autopilot(delta: float, i: Soldier.Intent) -> int:
	_ap_t += delta
	var bits := 0
	if _ap_nav == null:
		var lb := soldier.get_tree().get_first_node_in_group("level_builder") as LevelBuilder
		if lb:
			_ap_nav = Navigator.new(lb)
	var me := soldier.global_position
	var target: Soldier = null
	var best := INF
	for node in soldier.get_tree().get_nodes_in_group("soldiers"):
		var s := node as Soldier
		if s == null or s == soldier or s.is_dead:
			continue
		if GameState.mode == GameState.Mode.CAMPAIGN and s.team == soldier.team:
			continue
		var d := s.global_position.distance_to(me)
		if d < best:
			best = d
			target = s
	if target == null:
		var exit := soldier.get_tree().get_first_node_in_group("exit_zone") as Node3D
		if exit and _ap_nav:
			i.move = _ap_nav.steer(soldier, exit.global_position, delta)
		elif exit:
			i.move = (exit.global_position - me).normalized()
		else:
			i.move = Vector3(0, 0, -1)
		i.fire = false
		i.aim = Vector3.ZERO
		return 0
	var to := target.global_position - me
	to.y = 0.0
	var dir := to.normalized()
	_los.from = soldier.get_aim_point()
	_los.to = target.get_aim_point()
	var visible := soldier.get_world_3d().direct_space_state.intersect_ray(_los).is_empty()
	i.aim = dir
	i.fire = visible and best < 18.0
	var real := soldier.get_real_velocity()
	if i.move.length() > 0.5 and Vector2(real.x, real.z).length() < 0.8:
		_ap_stuck += delta
	else:
		_ap_stuck = 0.0
	if _ap_stuck > 0.4:
		_ap_detour = 0.8
		_ap_side = -_ap_side
		_ap_stuck = 0.0
	if _ap_detour > 0.0:
		_ap_detour -= delta
		i.move = (Vector3(_ap_side, 0, 0) + dir * 0.3).normalized()
	elif not visible and _ap_nav:
		i.move = _ap_nav.steer(soldier, target.global_position, delta)
	elif visible and best < 7.0:
		i.move = Vector3(dir.z, 0, -dir.x) * _ap_side * 0.8
		if fmod(_ap_t, 2.5) < delta:
			_ap_side = -_ap_side
	else:
		i.move = dir
	if fmod(_ap_t, 4.3) < delta:
		bits |= 2
	if not visible and best < 10.0 and fmod(_ap_t, 6.1) < delta:
		bits |= 1
	if soldier.weapon_slots.size() > 1 and fmod(_ap_t, 9.7) < delta:
		bits |= 8
	return bits


# ------------------------------------------------------------------ movement

func _read_move() -> Vector2:
	if touch and touch.move_stick and touch.move_stick.is_active():
		return touch.move_stick.output
	var v := Vector2.ZERO
	match scheme:
		Scheme.SOLO:
			# Single player: WASD and the arrow keys both move.
			v = _keys(KEY_A, KEY_D, KEY_W, KEY_S) + _keys(KEY_LEFT, KEY_RIGHT, KEY_UP, KEY_DOWN)
			v = v.normalized() if v.length_squared() > 1.0 else v
		Scheme.VERSUS_P1:
			v = _keys(KEY_A, KEY_D, KEY_W, KEY_S)
		Scheme.VERSUS_P2:
			v = _keys(KEY_LEFT, KEY_RIGHT, KEY_UP, KEY_DOWN)
	if v == Vector2.ZERO and joypad >= 0:
		v = Vector2(Input.get_joy_axis(joypad, JOY_AXIS_LEFT_X), Input.get_joy_axis(joypad, JOY_AXIS_LEFT_Y))
		if v.length() < 0.2:
			v = Vector2.ZERO
		elif v.length() > 1.0:
			v = v.normalized()
	return v


# ------------------------------------------------------------------ aim / fire
## Returns [aim_world: Vector3, fire: bool, wants_assist: bool]

func _read_aim(delta: float) -> Array:
	# 1) Touch aim stick (twin-stick) or touch fire button (versus).
	if touch:
		if touch.aim_stick and touch.aim_stick.is_active():
			var raw := touch.aim_stick.raw_vector
			if raw.length() > 0.12:
				return [_screen_to_world(raw.normalized()), touch.aim_stick.is_past_fire_threshold(), false]
		if touch.fire_button and touch.fire_button.is_pressed():
			return [Vector3.ZERO, true, true]
	# 2) Gamepad right stick / triggers.
	if joypad >= 0:
		var r := Vector2(Input.get_joy_axis(joypad, JOY_AXIS_RIGHT_X), Input.get_joy_axis(joypad, JOY_AXIS_RIGHT_Y))
		var trigger := Input.get_joy_axis(joypad, JOY_AXIS_TRIGGER_RIGHT) > 0.4 \
				or Input.is_joy_button_pressed(joypad, JOY_BUTTON_RIGHT_SHOULDER)
		if r.length() > 0.3:
			return [_screen_to_world(r.normalized()), trigger or r.length() > 0.8, false]
		if trigger:
			return [Vector3.ZERO, true, true]
	# 3) Mouse aim (desktop).
	if use_mouse and scheme != Scheme.VERSUS_P2:
		var vp := get_viewport()
		var mp := vp.get_mouse_position()
		var lmb := Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT)
		if mp.distance_squared_to(_last_mouse) > 4.0 or lmb:
			_mouse_aim_t = 2.5
		_last_mouse = mp
		_mouse_aim_t = maxf(_mouse_aim_t - delta, 0.0)
		if _mouse_aim_t > 0.0 and camera:
			var ground := _mouse_ground_point(mp)
			if ground != Vector3.INF:
				var d := ground - soldier.global_position
				d.y = 0.0
				if d.length() > 0.3:
					return [d.normalized(), lmb or _solo_fire_key(), false]
	# 4) Keyboard.
	match scheme:
		Scheme.SOLO:
			# Keyboard-only play: fire key + aim assist toward the nearest visible enemy.
			if _solo_fire_key():
				return [Vector3.ZERO, true, true]
		Scheme.VERSUS_P1:
			if Input.is_physical_key_pressed(KEY_SPACE):
				return [Vector3.ZERO, true, true]
		Scheme.VERSUS_P2:
			if Input.is_physical_key_pressed(KEY_ENTER) or Input.is_physical_key_pressed(KEY_KP_ENTER) \
					or Input.is_physical_key_pressed(KEY_KP_0):
				return [Vector3.ZERO, true, true]
	return [Vector3.ZERO, false, false]


## Single-player keyboard fire: J, Ctrl or Enter.
func _solo_fire_key() -> bool:
	return scheme == Scheme.SOLO and (_k(KEY_J) or _k(KEY_CTRL) or _k(KEY_ENTER) or _k(KEY_KP_ENTER))


func _mouse_ground_point(mp: Vector2) -> Vector3:
	var origin := camera.project_ray_origin(mp)
	var dir := camera.project_ray_normal(mp)
	if absf(dir.y) < 0.0001:
		return Vector3.INF
	var t := (Soldier.BULLET_HEIGHT - origin.y) / dir.y
	if t < 0.0:
		return Vector3.INF
	return origin + dir * t


## Bits: 1 grenade, 2 dash, 4 reload, 8 swap
func _read_actions() -> int:
	var bits := 0
	if touch:
		bits |= touch.get_action_bits()
	match scheme:
		Scheme.SOLO:
			if _k(KEY_Q) or _k(KEY_G) or Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT):
				bits |= 1
			if _k(KEY_SPACE) or _k(KEY_SHIFT):
				bits |= 2
			if _k(KEY_R):
				bits |= 4
			if _k(KEY_E) or _k(KEY_TAB):
				bits |= 8
		Scheme.VERSUS_P1:
			if _k(KEY_Q) or (use_mouse and Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT)):
				bits |= 1
			if _k(KEY_SHIFT):
				bits |= 2
			if _k(KEY_R):
				bits |= 4
			if _k(KEY_E):
				bits |= 8
		Scheme.VERSUS_P2:
			if _k(KEY_SLASH) or _k(KEY_KP_1):
				bits |= 1
			if _k(KEY_PERIOD) or _k(KEY_KP_2):
				bits |= 2
			if _k(KEY_SEMICOLON) or _k(KEY_KP_PERIOD):
				bits |= 4
			if _k(KEY_COMMA) or _k(KEY_KP_3):
				bits |= 8
	if joypad >= 0:
		if Input.is_joy_button_pressed(joypad, JOY_BUTTON_LEFT_SHOULDER) or Input.get_joy_axis(joypad, JOY_AXIS_TRIGGER_LEFT) > 0.5:
			bits |= 1
		if Input.is_joy_button_pressed(joypad, JOY_BUTTON_A):
			bits |= 2
		if Input.is_joy_button_pressed(joypad, JOY_BUTTON_X):
			bits |= 4
		if Input.is_joy_button_pressed(joypad, JOY_BUTTON_Y):
			bits |= 8
	return bits


# ------------------------------------------------------------------ aim assist

func _assist_aim(delta: float, move: Vector3) -> Vector3:
	_assist_timer -= delta
	if _assist_timer <= 0.0 or _assist_target == null or not is_instance_valid(_assist_target) or _assist_target.is_dead:
		_assist_timer = 0.12
		_assist_target = _find_assist_target(move)
	if _assist_target and is_instance_valid(_assist_target) and not _assist_target.is_dead:
		var d := _assist_target.global_position - soldier.global_position
		d.y = 0.0
		if d.length() > 0.1:
			return d.normalized()
	return Vector3.ZERO


func _find_assist_target(move: Vector3) -> Soldier:
	var facing := move.normalized() if move.length_squared() > 0.04 else soldier.aim_direction()
	var best: Soldier = null
	var best_score := INF
	var space := soldier.get_world_3d().direct_space_state
	for node in soldier.get_tree().get_nodes_in_group("soldiers"):
		var s := node as Soldier
		if s == null or s == soldier or s.is_dead:
			continue
		if GameState.mode == GameState.Mode.CAMPAIGN and s.team == soldier.team:
			continue
		var d := s.global_position - soldier.global_position
		d.y = 0.0
		var dist := d.length()
		if dist > ASSIST_RANGE or dist < 0.01:
			continue
		var c := facing.dot(d / dist)
		if c < ASSIST_COS:
			continue
		_los.from = soldier.get_aim_point()
		_los.to = s.get_aim_point()
		if not space.intersect_ray(_los).is_empty():
			continue
		var score := dist * (2.0 - c)
		if score < best_score:
			best_score = score
			best = s
	return best


# ------------------------------------------------------------------ helpers

func _screen_to_world(v: Vector2) -> Vector3:
	if v == Vector2.ZERO:
		return Vector3.ZERO
	if camera == null:
		return Vector3(v.x, 0, v.y)
	var b := camera.global_transform.basis
	var right := Vector3(b.x.x, 0, b.x.z).normalized()
	var fwd := Vector3(-b.z.x, 0, -b.z.z).normalized()
	var w := right * v.x - fwd * v.y
	return w.limit_length(1.0)


func _keys(left: Key, right: Key, up: Key, down: Key) -> Vector2:
	var v := Vector2(float(_k(right)) - float(_k(left)), float(_k(down)) - float(_k(up)))
	return v.normalized() if v.length_squared() > 1.0 else v


func _k(key: Key) -> bool:
	return Input.is_physical_key_pressed(key)
