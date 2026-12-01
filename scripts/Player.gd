class_name Player
extends CharacterBody3D
## Twin-stick player controller.
## Left stick  -> camera-relative movement on the XZ plane.
## Right stick -> aim (Y-axis yaw of AimPivot); auto-fires when pushed past the stick's fire threshold (75%).
## Desktop fallback for testing: WASD = move, arrow keys = aim + fire.

signal health_changed(current: int, maximum: int)
signal died

@export var move_speed: float = 5.5
@export var acceleration: float = 40.0
@export var aim_turn_speed: float = 22.0
@export var max_health: int = 100

@export_group("Weapon")
@export var fire_rate: float = 8.0
@export var bullet_speed: float = 45.0
@export var bullet_damage: int = 25
@export var spread_degrees: float = 2.5
## Firing reveals the player's position to enemies (muzzle flash) for this long, even in the dark.
@export var reveal_time_after_shot: float = 0.6

@export_group("Haptics")
@export var haptics_enabled: bool = true
@export var fire_haptic_ms: int = 15
@export var damage_haptic_ms: int = 90

@export_group("Flashlight")
@export var flashlight_energy: float = 8.0
@export var flashlight_fade_time: float = 0.6
@export var flashlight_tilt_degrees: float = -7.0
## If false the flashlight (and its shadow pass) is disabled in daylight to save GPU time.
@export var flashlight_always_on: bool = false

@onready var aim_pivot: Node3D = $AimPivot
@onready var muzzle: Marker3D = $AimPivot/Gun/Muzzle
@onready var flashlight: SpotLight3D = $AimPivot/Gun/Muzzle/Flashlight
@onready var body_mesh: MeshInstance3D = $Body

var health: int = 0
var is_dead: bool = false

var _move_stick: VirtualJoystick
var _aim_stick: VirtualJoystick
var _bullet_pool: BulletPool
var _camera_rig: CameraRig
var _fire_cooldown: float = 0.0
var _reveal_timer: float = 0.0
var _hit_flash_timer: float = 0.0
var _target_yaw: float = 0.0
var _cos_spot_half_angle: float = 0.0
var _flashlight_tween: Tween
var _gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity")
var _cam_right: Vector3 = Vector3.RIGHT
var _cam_forward: Vector3 = Vector3.FORWARD

static var _hit_material: StandardMaterial3D


func _ready() -> void:
	health = max_health
	var tree := get_tree()
	_move_stick = tree.get_first_node_in_group("move_stick") as VirtualJoystick
	_aim_stick = tree.get_first_node_in_group("aim_stick") as VirtualJoystick
	_bullet_pool = tree.get_first_node_in_group("bullet_pool") as BulletPool
	_camera_rig = tree.get_first_node_in_group("camera_rig") as CameraRig

	flashlight.rotation_degrees.x = flashlight_tilt_degrees
	_cos_spot_half_angle = cos(deg_to_rad(flashlight.spot_angle))  # spot_angle is the half-angle

	if _hit_material == null:
		_hit_material = StandardMaterial3D.new()
		_hit_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_hit_material.albedo_color = Color(1.0, 0.25, 0.2)

	var tunnel := tree.get_first_node_in_group("tunnel_cycle") as TunnelCycleManager
	if tunnel:
		tunnel.phase_changed.connect(_on_phase_changed)
		_set_flashlight(tunnel.is_tunnel() or flashlight_always_on, true)
	else:
		_set_flashlight(true, true)


func _physics_process(delta: float) -> void:
	if is_dead:
		return
	_update_camera_axes()

	# --- Movement (XZ plane, camera-relative) ---
	var move_in := _read_move_input()
	var target_velocity := _stick_to_world(move_in) * move_speed
	velocity.x = move_toward(velocity.x, target_velocity.x, acceleration * delta)
	velocity.z = move_toward(velocity.z, target_velocity.z, acceleration * delta)
	if is_on_floor():
		velocity.y = 0.0
	else:
		velocity.y -= _gravity * delta
	move_and_slide()

	# --- Aim (Y-axis yaw) ---
	var aim_in := _read_aim_input()
	var wants_fire := false
	if aim_in.length_squared() > 0.0025:
		var aim_world := _stick_to_world(aim_in.normalized())
		_target_yaw = atan2(-aim_world.x, -aim_world.z)
		wants_fire = aim_in.length() >= _fire_threshold()
	elif target_velocity.length_squared() > 0.01:
		# Not aiming: face the movement direction.
		_target_yaw = atan2(-target_velocity.x, -target_velocity.z)
	aim_pivot.rotation.y = lerp_angle(aim_pivot.rotation.y, _target_yaw, 1.0 - exp(-aim_turn_speed * delta))

	# --- Weapon ---
	_fire_cooldown = maxf(_fire_cooldown - delta, 0.0)
	_reveal_timer = maxf(_reveal_timer - delta, 0.0)
	if wants_fire and _fire_cooldown <= 0.0:
		_fire()
		_fire_cooldown = 1.0 / fire_rate

	# --- Hit flash ---
	if _hit_flash_timer > 0.0:
		_hit_flash_timer -= delta
		if _hit_flash_timer <= 0.0:
			body_mesh.material_override = null


# ---------------------------------------------------------------- input

func _read_move_input() -> Vector2:
	if _move_stick and _move_stick.is_active():
		return _move_stick.output
	return _keyboard_vector(KEY_A, KEY_D, KEY_W, KEY_S)


func _read_aim_input() -> Vector2:
	if _aim_stick and _aim_stick.is_active():
		return _aim_stick.raw_vector
	return _keyboard_vector(KEY_LEFT, KEY_RIGHT, KEY_UP, KEY_DOWN)


func _fire_threshold() -> float:
	return _aim_stick.fire_threshold if _aim_stick else 0.75


func _keyboard_vector(left: Key, right: Key, up: Key, down: Key) -> Vector2:
	var v := Vector2(
		float(Input.is_physical_key_pressed(right)) - float(Input.is_physical_key_pressed(left)),
		float(Input.is_physical_key_pressed(down)) - float(Input.is_physical_key_pressed(up)))
	return v.normalized() if v.length_squared() > 1.0 else v


func _update_camera_axes() -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var b := cam.global_transform.basis
	_cam_right = Vector3(b.x.x, 0.0, b.x.z).normalized()
	_cam_forward = Vector3(-b.z.x, 0.0, -b.z.z).normalized()


## Screen-space stick vector (y down) -> world XZ direction relative to the camera.
func _stick_to_world(v: Vector2) -> Vector3:
	return _cam_right * v.x - _cam_forward * v.y


# ---------------------------------------------------------------- weapon

func _fire() -> void:
	if _bullet_pool == null:
		return
	var dir := -muzzle.global_transform.basis.z
	dir.y = 0.0
	dir = dir.normalized().rotated(Vector3.UP, deg_to_rad(randf_range(-spread_degrees, spread_degrees)))
	if _bullet_pool.fire(muzzle.global_position, dir, bullet_speed, bullet_damage, BulletPool.Team.PLAYER):
		_reveal_timer = reveal_time_after_shot
		_vibrate(fire_haptic_ms)


func _vibrate(duration_ms: int) -> void:
	if haptics_enabled:
		# Requires the VIBRATE permission in the Android export preset.
		Input.vibrate_handheld(duration_ms)


# ---------------------------------------------------------------- flashlight

func _on_phase_changed(is_tunnel: bool) -> void:
	_set_flashlight(is_tunnel or flashlight_always_on, false)


func _set_flashlight(on: bool, instant: bool) -> void:
	if _flashlight_tween:
		_flashlight_tween.kill()
	var target := flashlight_energy if on else 0.0
	if instant:
		flashlight.light_energy = target
		flashlight.visible = on
		return
	flashlight.visible = true
	_flashlight_tween = create_tween()
	_flashlight_tween.tween_property(flashlight, "light_energy", target, flashlight_fade_time)
	if not on:
		# Fully disable the light so its shadow map is not rendered in daylight.
		_flashlight_tween.tween_callback(flashlight.hide)


## True if a world point is inside the flashlight cone (range + angle, flattened to XZ).
## Line of sight is checked by the caller (enemy RayCast3D).
func is_point_illuminated(point: Vector3) -> bool:
	if not flashlight.visible or flashlight.light_energy < 0.5:
		return false
	var origin := flashlight.global_position
	var to_point := point - origin
	to_point.y = 0.0
	var dist := to_point.length()
	if dist > flashlight.spot_range or dist < 0.001:
		return false
	var forward := -flashlight.global_transform.basis.z
	forward.y = 0.0
	return forward.normalized().dot(to_point / dist) >= _cos_spot_half_angle


func is_revealed() -> bool:
	return _reveal_timer > 0.0


func get_aim_point() -> Vector3:
	return global_position + Vector3(0.0, 1.2, 0.0)


# ---------------------------------------------------------------- damage

func take_damage(amount: int, _hit_direction: Vector3 = Vector3.ZERO) -> void:
	if is_dead:
		return
	health = maxi(health - amount, 0)
	health_changed.emit(health, max_health)
	_vibrate(damage_haptic_ms)
	body_mesh.material_override = _hit_material
	_hit_flash_timer = 0.12
	if _camera_rig:
		_camera_rig.add_shake(0.35)
	if health == 0:
		_die()


func _die() -> void:
	is_dead = true
	velocity = Vector3.ZERO
	collision_layer = 0
	_set_flashlight(false, false)
	var t := create_tween()
	t.tween_property(self, "rotation_degrees:x", -90.0, 0.4).set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)
	died.emit()
