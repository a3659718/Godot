class_name Soldier
extends CharacterBody3D
## The one body used by every character: human players (local or networked) and AI enemies.
##
## A controller node (LocalInputController / AIBrain / network input) fills `intent` every physics
## frame; the Soldier turns that intent into movement, aiming, shooting, reloading, dashing,
## grenade throws and animation. Damage is only ever applied on the authority (single player,
## local versus, or the dedicated server).
##
## Roles:
##   AUTHORITY - full simulation (offline modes and the online server)
##   PREDICTED - the local player's soldier on an online client: moves instantly from local input,
##               shows cosmetic shots, but health/ammo/kills come from server snapshots
##   PUPPET    - remote soldiers on a client: interpolated from snapshots

signal died(soldier: Soldier, killer_id: int)
signal damaged(soldier: Soldier, amount: int, attacker_id: int)
signal fired(soldier: Soldier, origin: Vector3, direction: Vector3, weapon_index: int, rng_seed: int)
signal grenade_thrown(soldier: Soldier, origin: Vector3, velocity: Vector3)

enum Role { AUTHORITY, PREDICTED, PUPPET }

const BULLET_HEIGHT := 1.0
const LAYER_WORLD := 1
const LAYER_PLAYERS := 2
const LAYER_ENEMIES := 4
const MAX_SLOTS := 2
const DASH_SPEED := 13.0
const DASH_TIME := 0.22
const DASH_COOLDOWN := 1.6
const THROW_TIME := 0.5
const THROW_RELEASE := 0.18
const SPAWN_PROTECTION := 1.5


class Intent:
	var move: Vector3 = Vector3.ZERO  # world XZ, length 0..1
	var aim: Vector3 = Vector3.ZERO   # world XZ direction, zero = no aim input
	var fire: bool = false
	var grenade: bool = false         # edge-triggered actions are consumed by the Soldier
	var dash: bool = false
	var reload: bool = false
	var swap: bool = false

	func to_bits() -> int:
		return int(fire) | (int(grenade) << 1) | (int(dash) << 2) | (int(reload) << 3) | (int(swap) << 4)

	func from_bits(bits: int) -> void:
		fire = (bits & 1) != 0
		grenade = grenade or (bits & 2) != 0
		dash = dash or (bits & 4) != 0
		reload = reload or (bits & 8) != 0
		swap = swap or (bits & 16) != 0


var intent: Intent = Intent.new()

# Identity
var soldier_id: int = 0
var team: int = 0
var display_name: String = ""
var character: String = "Rogue"
var is_player: bool = false
var is_local: bool = false
var role: Role = Role.AUTHORITY
var label_color: Color = Color.WHITE

# Stats
var max_health: int = 100
var health: int = 100
var armor: int = 0
var max_armor: int = 100
var move_speed: float = 5.5
var damage_scale: float = 1.0
var kills: int = 0
var deaths: int = 0
var is_dead: bool = false
var cheer: bool = false
var body_scale: float = 1.0

# Weapons: Array of [weapon_index, mag, reserve]
var weapon_slots: Array = []
var current_slot: int = 0
var grenades: int = 1
var max_grenades: int = 3

var aim_yaw: float = 0.0
var last_input_seq: int = 0
var friendly_fire: bool = false

var visual: CharacterVisual
var flashlight: SpotLight3D

var _fire_cd: float = 0.0
var _reload_t: float = 0.0
var _dash_t: float = 0.0
var _dash_cd: float = 0.0
var _dash_dir: Vector3 = Vector3.ZERO
var _throw_t: float = 0.0
var _throw_pending: bool = false
var _hit_t: float = 0.0
var _reveal_t: float = 0.0
var _protect_t: float = 0.0
var _firing_anim_t: float = 0.0
var _cos_spot: float = 0.87
var _gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity")
var _anim: Dictionary = {}
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _bullet_pool: BulletPool
var _grenades: GrenadeSystem
var _blob: MeshInstance3D
var _name_label: Label3D
var _collision: CollisionShape3D

# Puppet interpolation
var net_target_pos: Vector3 = Vector3.ZERO
var net_target_yaw: float = 0.0
var net_speed: float = 0.0
var net_flags: int = 0

static var _blob_material: StandardMaterial3D
static var _laser_material: StandardMaterial3D
static var _hp_shader: Shader

var _hp_bar: MeshInstance3D
var _hp_mat: ShaderMaterial
var _hp_show_t: float = 0.0
var _laser: MeshInstance3D
var _laser_ray: PhysicsRayQueryParameters3D


## Called before add_child(). cfg keys: id, team, name, character, is_player, is_local, role,
## hp, armor, speed, weapon, grenades, damage_scale, label_color
func configure(cfg: Dictionary) -> void:
	soldier_id = cfg.get("id", 0)
	team = cfg.get("team", 0)
	display_name = cfg.get("name", "")
	character = cfg.get("character", "Rogue")
	is_player = cfg.get("is_player", false)
	is_local = cfg.get("is_local", false)
	role = cfg.get("role", Role.AUTHORITY)
	max_health = cfg.get("hp", 100)
	health = max_health
	armor = cfg.get("armor", 0)
	move_speed = cfg.get("speed", 5.5)
	damage_scale = cfg.get("damage_scale", 1.0)
	grenades = cfg.get("grenades", 1)
	label_color = cfg.get("label_color", Color.WHITE)
	friendly_fire = cfg.get("friendly_fire", false)
	body_scale = cfg.get("scale", 1.0)
	weapon_slots = [[int(cfg.get("weapon", WeaponDB.PISTOL)), 0, 0]]
	_refill_slot(0)


func _ready() -> void:
	add_to_group("soldiers")
	collision_layer = LAYER_PLAYERS if is_player else LAYER_ENEMIES
	collision_mask = LAYER_WORLD | LAYER_PLAYERS | LAYER_ENEMIES
	_collision = CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = minf(0.35 * body_scale, 0.55)
	capsule.height = 1.7 * body_scale
	_collision.shape = capsule
	_collision.position.y = 0.85 * body_scale
	add_child(_collision)

	visual = CharacterVisual.new()
	add_child(visual)
	visual.setup(character)
	visual.scale = Vector3.ONE * body_scale
	visual.set_weapon(current_weapon_index())

	_add_blob_shadow()
	if is_local and not GameState.is_dedicated_server:
		_add_laser()
	if is_player:
		_add_flashlight()
		if GameState.mode != GameState.Mode.CAMPAIGN:
			_add_name_label()

	_bullet_pool = get_tree().get_first_node_in_group("bullet_pool") as BulletPool
	_grenades = get_tree().get_first_node_in_group("grenade_system") as GrenadeSystem
	_rng.randomize()
	net_target_pos = global_position
	_protect_t = SPAWN_PROTECTION if is_player and GameState.mode != GameState.Mode.CAMPAIGN else 0.0


func _add_blob_shadow() -> void:
	if _blob_material == null:
		_blob_material = StandardMaterial3D.new()
		_blob_material.albedo_texture = load("res://assets/sprites/blob_shadow.png")
		_blob_material.albedo_color = Color(0, 0, 0, 0.55)
		_blob_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_blob_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_blob = MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(1.1, 1.1)
	q.orientation = PlaneMesh.FACE_Y
	_blob.mesh = q
	_blob.material_override = _blob_material
	_blob.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_blob.position.y = 0.02
	add_child(_blob)


## Faint aiming laser for the local player (helps a lot with touch aiming).
func _add_laser() -> void:
	if _laser_material == null:
		_laser_material = StandardMaterial3D.new()
		_laser_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_laser_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_laser_material.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		_laser_material.albedo_color = Color(1.0, 0.25, 0.2, 0.5)
	_laser = MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.025, 0.025, 1.0)
	_laser.mesh = bm
	_laser.material_override = _laser_material
	_laser.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_laser.top_level = true
	add_child(_laser)
	_laser_ray = PhysicsRayQueryParameters3D.new()
	_laser_ray.collision_mask = LAYER_WORLD | LAYER_PLAYERS | LAYER_ENEMIES
	_laser_ray.exclude = [get_rid()]


func _update_laser() -> void:
	if _laser == null:
		return
	_laser.visible = not is_dead and _dash_t <= 0.0
	if not _laser.visible:
		return
	var origin := muzzle_origin()
	var dir := aim_direction()
	var length := 9.0
	_laser_ray.from = origin
	_laser_ray.to = origin + dir * length
	var hit := get_world_3d().direct_space_state.intersect_ray(_laser_ray)
	if not hit.is_empty():
		length = origin.distance_to(hit["position"])
	_laser.global_transform = Transform3D(Basis.looking_at(dir, Vector3.UP) * Basis.from_scale(Vector3(1, 1, maxf(length, 0.05))), origin + dir * length * 0.5)


## Small health bar above enemies / other players, shown for a few seconds after they get hit.
func _show_hp_bar() -> void:
	if is_local or GameState.is_dedicated_server:
		return
	if _hp_bar == null:
		if _hp_shader == null:
			_hp_shader = load("res://shaders/hp_bar.gdshader")
		_hp_mat = ShaderMaterial.new()
		_hp_mat.shader = _hp_shader
		if not is_player:
			_hp_mat.set_shader_parameter("fill_color", Color(0.95, 0.3, 0.25))
		_hp_bar = MeshInstance3D.new()
		var q := QuadMesh.new()
		q.size = Vector2(0.9, 0.13) * maxf(body_scale, 1.0)
		_hp_bar.mesh = q
		_hp_bar.material_override = _hp_mat
		_hp_bar.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_hp_bar.position.y = 2.0 * body_scale + 0.15
		add_child(_hp_bar)
	_hp_mat.set_shader_parameter("ratio", clampf(float(health) / float(max_health), 0.0, 1.0))
	_hp_bar.visible = true
	_hp_show_t = 4.0


func _add_flashlight() -> void:
	flashlight = SpotLight3D.new()
	flashlight.light_color = Color(1, 0.95, 0.82)
	flashlight.light_energy = 0.0
	flashlight.spot_range = 16.0
	flashlight.spot_angle = 30.0
	flashlight.spot_attenuation = 0.9
	flashlight.spot_angle_attenuation = 0.6
	# Only locally controlled players cast shadows (mobile budget: 1-2 shadowed lights).
	flashlight.shadow_enabled = is_local and not GameState.is_low_quality()
	flashlight.shadow_bias = 0.05
	flashlight.position = Vector3(0, 1.35, 0)
	flashlight.visible = false
	add_child(flashlight)
	_cos_spot = cos(deg_to_rad(flashlight.spot_angle))


func _add_name_label() -> void:
	_name_label = Label3D.new()
	_name_label.text = display_name
	_name_label.font = UITheme.font()
	_name_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_name_label.no_depth_test = true
	_name_label.fixed_size = false
	_name_label.pixel_size = 0.006
	_name_label.font_size = 40
	_name_label.outline_size = 10
	_name_label.modulate = label_color
	_name_label.position.y = 2.15
	add_child(_name_label)


# ================================================================ weapons

func current_weapon_index() -> int:
	return int(weapon_slots[current_slot][0])


func current_def() -> Dictionary:
	return WeaponDB.get_def(current_weapon_index())


func current_mag() -> int:
	return int(weapon_slots[current_slot][1])


func current_reserve() -> int:
	return int(weapon_slots[current_slot][2])


func is_reloading() -> bool:
	return _reload_t > 0.0


func dash_ready_ratio() -> float:
	return 1.0 - clampf(_dash_cd / DASH_COOLDOWN, 0.0, 1.0)


func _refill_slot(slot: int) -> void:
	var def := WeaponDB.get_def(int(weapon_slots[slot][0]))
	weapon_slots[slot][1] = def["mag"]
	weapon_slots[slot][2] = def["reserve"]


func give_weapon(index: int) -> void:
	for i in weapon_slots.size():
		if int(weapon_slots[i][0]) == index:
			add_ammo_to_slot(i, 2)
			return
	if weapon_slots.size() < MAX_SLOTS:
		weapon_slots.append([index, 0, 0])
		_refill_slot(weapon_slots.size() - 1)
		_switch_to(weapon_slots.size() - 1)
	else:
		# Replace the slot that isn't the default blaster.
		var slot := current_slot if int(weapon_slots[current_slot][0]) != WeaponDB.PISTOL else 1 - current_slot
		weapon_slots[slot] = [index, 0, 0]
		_refill_slot(slot)
		_switch_to(slot)


func add_ammo_to_slot(slot: int, mags: int) -> void:
	var def := WeaponDB.get_def(int(weapon_slots[slot][0]))
	if int(def["reserve"]) < 0:
		return
	weapon_slots[slot][2] = mini(int(weapon_slots[slot][2]) + int(def["mag"]) * mags, int(def["reserve"]) * 2)


func add_ammo_all() -> void:
	for i in weapon_slots.size():
		add_ammo_to_slot(i, 2)


func heal(amount: int) -> bool:
	if health >= max_health:
		return false
	health = mini(health + amount, max_health)
	return true


func add_armor(amount: int) -> bool:
	if armor >= max_armor:
		return false
	armor = mini(armor + amount, max_armor)
	return true


func add_grenade(amount: int) -> bool:
	if grenades >= max_grenades:
		return false
	grenades = mini(grenades + amount, max_grenades)
	return true


func _switch_to(slot: int) -> void:
	current_slot = slot
	_reload_t = 0.0
	_fire_cd = 0.15
	visual.set_weapon(current_weapon_index())
	if is_local:
		Audio.play("swap")


func bullet_mask() -> int:
	if GameState.mode == GameState.Mode.CAMPAIGN:
		return LAYER_WORLD | (LAYER_ENEMIES if is_player else LAYER_PLAYERS)
	return LAYER_WORLD | LAYER_PLAYERS | LAYER_ENEMIES


func aim_direction() -> Vector3:
	return Vector3(-sin(aim_yaw), 0.0, -cos(aim_yaw))


## Logical bullet origin: fixed chest height, slightly ahead of the body (outside our own capsule).
func muzzle_origin() -> Vector3:
	var fwd := aim_direction()
	return Vector3(global_position.x, global_position.y + BULLET_HEIGHT, global_position.z) + fwd * 0.55 \
		+ Vector3(fwd.z, 0, -fwd.x) * -0.12


# ================================================================ main loop

func _physics_process(delta: float) -> void:
	if role == Role.PUPPET:
		_puppet_update(delta)
		_update_visual(delta)
		return
	if is_dead:
		velocity = Vector3.ZERO
		_update_visual(delta)
		return

	_tick_timers(delta)
	_handle_actions()
	_move(delta)
	_aim(delta)
	_handle_fire()
	_update_laser()
	_update_visual(delta)


func _tick_timers(delta: float) -> void:
	_fire_cd = maxf(_fire_cd - delta, 0.0)
	_dash_cd = maxf(_dash_cd - delta, 0.0)
	_dash_t = maxf(_dash_t - delta, 0.0)
	_hit_t = maxf(_hit_t - delta, 0.0)
	_reveal_t = maxf(_reveal_t - delta, 0.0)
	_firing_anim_t = maxf(_firing_anim_t - delta, 0.0)
	if _protect_t > 0.0:
		_protect_t -= delta
		visual.visible = _protect_t <= 0.0 or int(_protect_t * 12.0) % 2 == 0
	if _throw_t > 0.0:
		_throw_t -= delta
		if _throw_pending and _throw_t <= THROW_TIME - THROW_RELEASE:
			_throw_pending = false
			_release_grenade()
	if _reload_t > 0.0:
		_reload_t -= delta
		if _reload_t <= 0.0:
			_finish_reload()


func _handle_actions() -> void:
	if intent.swap:
		intent.swap = false
		if weapon_slots.size() > 1:
			_switch_to(1 - current_slot)
	if intent.reload:
		intent.reload = false
		_start_reload()
	if intent.dash:
		intent.dash = false
		if _dash_cd <= 0.0:
			var dir := intent.move if intent.move.length_squared() > 0.04 else aim_direction()
			_dash_dir = Vector3(dir.x, 0, dir.z).normalized()
			_dash_t = DASH_TIME
			_dash_cd = DASH_COOLDOWN
			if is_local:
				Audio.play("dash")
	if intent.grenade:
		intent.grenade = false
		if grenades > 0 and _throw_t <= 0.0 and _dash_t <= 0.0:
			grenades -= 1
			_throw_t = THROW_TIME
			_throw_pending = true
			visual.play_upper_oneshot("throw")


func _move(delta: float) -> void:
	var speed := move_speed * float(current_def()["move_mult"])
	if _reload_t > 0.0:
		speed *= 0.85
	var target := intent.move * speed
	if _dash_t > 0.0:
		target = _dash_dir * DASH_SPEED
		velocity.x = target.x
		velocity.z = target.z
	else:
		velocity.x = move_toward(velocity.x, target.x, 45.0 * delta)
		velocity.z = move_toward(velocity.z, target.z, 45.0 * delta)
	if is_on_floor():
		velocity.y = 0.0
	else:
		velocity.y -= _gravity * delta
	move_and_slide()


func _aim(delta: float) -> void:
	var dir := intent.aim
	if dir.length_squared() < 0.0001 and intent.move.length_squared() > 0.01:
		dir = intent.move
	if dir.length_squared() > 0.0001:
		var target_yaw := atan2(-dir.x, -dir.z)
		aim_yaw = lerp_angle(aim_yaw, target_yaw, 1.0 - exp(-24.0 * delta))
	visual.rotation.y = aim_yaw
	if flashlight:
		flashlight.rotation = Vector3(deg_to_rad(-8.0), aim_yaw, 0.0)


func _handle_fire() -> void:
	if not intent.fire or _dash_t > 0.0 or _throw_t > 0.0:
		return
	if _reload_t > 0.0 or _fire_cd > 0.0:
		return
	var slot: Array = weapon_slots[current_slot]
	if int(slot[1]) <= 0:
		_start_reload()
		return
	var def := current_def()
	slot[1] = int(slot[1]) - 1
	_fire_cd = 1.0 / float(def["rate"])
	_firing_anim_t = 0.25
	_reveal_t = 0.6
	var origin := muzzle_origin()
	var dir := aim_direction()
	var shot_seed := _rng.randi()
	shoot_pellets(origin, dir, current_weapon_index(), shot_seed, role == Role.PREDICTED)
	fired.emit(self, origin, dir, current_weapon_index(), shot_seed)
	if int(slot[1]) <= 0:
		_start_reload()


## Spawns the pellets of one shot. Deterministic for a given seed so clients can replay remote shots.
func shoot_pellets(origin: Vector3, dir: Vector3, weapon_index: int, rng_seed: int, visual_only: bool) -> void:
	if _bullet_pool == null:
		return
	var def := WeaponDB.get_def(weapon_index)
	var rng := RandomNumberGenerator.new()
	rng.seed = rng_seed
	var spread: float = def["spread"]
	var pellets: int = def["pellets"]
	var dmg := int(round(float(def["damage"]) * damage_scale))
	var flash_pos := visual.get_muzzle_position() if visual else origin
	for i in pellets:
		var d := dir.rotated(Vector3.UP, deg_to_rad(rng.randf_range(-spread, spread)))
		_bullet_pool.fire(origin, d, float(def["speed"]), dmg, bullet_mask(), soldier_id, def["tracer"],
				visual_only, flash_pos if i == 0 else Vector3.INF)
	var snd: String = def["sound"] if is_player else "enemy_shot"
	if is_local:
		Audio.play(snd)
		GameState.vibrate(12)
	else:
		Audio.play_at(snd, origin)


func _start_reload() -> void:
	if _reload_t > 0.0:
		return
	var slot: Array = weapon_slots[current_slot]
	var def := current_def()
	if int(slot[1]) >= int(def["mag"]):
		return
	if int(slot[2]) == 0:
		return  # no reserve left
	_reload_t = float(def["reload"])
	if is_local:
		Audio.play("reload")


func _finish_reload() -> void:
	var slot: Array = weapon_slots[current_slot]
	var def := current_def()
	var need := int(def["mag"]) - int(slot[1])
	if int(slot[2]) < 0:
		slot[1] = def["mag"]
	else:
		var take := mini(need, int(slot[2]))
		slot[1] = int(slot[1]) + take
		slot[2] = int(slot[2]) - take


func _release_grenade() -> void:
	if role == Role.PREDICTED:
		return  # the server throws the real grenade
	var dir := aim_direction()
	var origin := global_position + Vector3(0, 1.5, 0) + dir * 0.4
	var vel := dir * 9.0 + Vector3(0, 4.5, 0)
	if _grenades:
		_grenades.throw_grenade(origin, vel, soldier_id, team)
	grenade_thrown.emit(self, origin, vel)


func _update_visual(delta: float) -> void:
	if visual == null:
		return
	if _hp_bar and _hp_bar.visible:
		_hp_show_t -= delta
		if _hp_show_t <= 0.0 or is_dead:
			_hp_bar.visible = false
	var flat_speed := Vector2(velocity.x, velocity.z).length()
	var backwards := false
	if flat_speed > 0.5:
		var mv := Vector3(velocity.x, 0, velocity.z) / flat_speed
		backwards = mv.dot(aim_direction()) < -0.4
	if role == Role.PUPPET:
		flat_speed = net_speed
	_anim["dead"] = is_dead
	_anim["cheer"] = cheer
	_anim["dashing"] = _dash_t > 0.0 or (role == Role.PUPPET and (net_flags & 2) != 0)
	_anim["speed"] = flat_speed
	_anim["backwards"] = backwards
	_anim["two_handed"] = bool(current_def()["two_handed"])
	_anim["throwing"] = _throw_t > 0.0
	_anim["hit"] = _hit_t > 0.0
	_anim["reloading"] = _reload_t > 0.0 or (role == Role.PUPPET and (net_flags & 4) != 0)
	_anim["firing"] = _firing_anim_t > 0.0 or (role == Role.PUPPET and (net_flags & 8) != 0)
	visual.update_state(delta, _anim)


# ================================================================ damage

func take_damage(amount: int, _hit_direction: Vector3 = Vector3.ZERO, attacker_id: int = -1) -> void:
	if is_dead or role != Role.AUTHORITY:
		return
	if _protect_t > 0.0 or (_dash_t > 0.0 and _dash_t < DASH_TIME * 0.8):
		return  # spawn protection / dodge i-frames
	var absorbed := mini(armor, int(amount * 0.6))
	armor -= absorbed
	health = maxi(health - (amount - absorbed), 0)
	play_hit_feedback()
	damaged.emit(self, amount, attacker_id)
	if health == 0:
		die(attacker_id)


## Cosmetic part of being hit; also called on clients when the server reports a hit.
func play_hit_feedback() -> void:
	_hit_t = 0.2
	_show_hp_bar()
	if visual:
		visual.flash_hit()
	if is_local:
		Audio.play("hurt")
		GameState.vibrate(70)


func die(killer_id: int) -> void:
	if is_dead:
		return
	is_dead = true
	health = 0
	deaths += 1
	if _laser:
		_laser.visible = false
	collision_layer = 0
	velocity = Vector3.ZERO
	_reload_t = 0.0
	_dash_t = 0.0
	if flashlight:
		flashlight.visible = false
	Audio.play_at("death", global_position)
	died.emit(self, killer_id)


func respawn(at: Vector3) -> void:
	global_position = at
	net_target_pos = at
	is_dead = false
	cheer = false
	health = max_health
	armor = 0
	grenades = 1
	weapon_slots = [[WeaponDB.PISTOL, 0, 0]]
	current_slot = 0
	_refill_slot(0)
	visual.set_weapon(WeaponDB.PISTOL)
	collision_layer = LAYER_PLAYERS if is_player else LAYER_ENEMIES
	_protect_t = SPAWN_PROTECTION
	_reload_t = 0.0
	_throw_t = 0.0
	_dash_cd = 0.0


# ================================================================ perception helpers (used by AI)

func set_flashlight(on: bool) -> void:
	if flashlight == null:
		return
	flashlight.visible = on and not is_dead
	flashlight.light_energy = 7.0 if on else 0.0


func is_point_illuminated(point: Vector3) -> bool:
	if flashlight == null or not flashlight.visible:
		return false
	var to := point - global_position
	to.y = 0.0
	var dist := to.length()
	if dist > flashlight.spot_range or dist < 0.001:
		return false
	return aim_direction().dot(to / dist) >= _cos_spot


func is_revealed() -> bool:
	return _reveal_t > 0.0


func get_aim_point() -> Vector3:
	return global_position + Vector3(0, BULLET_HEIGHT, 0)


# ================================================================ networking

## Flags: 1 dead, 2 dashing, 4 reloading, 8 firing
func get_net_flags() -> int:
	return int(is_dead) | (int(_dash_t > 0.0) << 1) | (int(_reload_t > 0.0) << 2) | (int(_firing_anim_t > 0.0) << 3)


func apply_net_state(pos: Vector3, yaw: float, speed: float, flags: int, hp: int, arm: int,
		weapon_index: int, mag: int, reserve: int, gren: int, k: int, d: int) -> void:
	net_flags = flags
	var now_dead := (flags & 1) != 0
	if now_dead and not is_dead:
		is_dead = true
		collision_layer = 0
		if flashlight:
			flashlight.visible = false
	elif not now_dead and is_dead:
		is_dead = false
		collision_layer = LAYER_PLAYERS
		global_position = pos
	health = hp
	armor = arm
	grenades = gren
	kills = k
	deaths = d
	if weapon_index != current_weapon_index():
		weapon_slots[current_slot][0] = weapon_index
		visual.set_weapon(weapon_index)
	weapon_slots[current_slot][1] = mag
	weapon_slots[current_slot][2] = reserve
	if role == Role.PUPPET:
		net_target_pos = pos
		net_target_yaw = yaw
		net_speed = speed


## Smoothly corrects the predicted local soldier toward the server's authoritative position.
func reconcile(server_pos: Vector3) -> void:
	var err := server_pos - global_position
	err.y = 0.0
	if err.length() > 2.5:
		global_position = server_pos
	elif err.length() > 0.08:
		global_position += err * 0.25


func _puppet_update(delta: float) -> void:
	var w := 1.0 - exp(-14.0 * delta)
	global_position = global_position.lerp(net_target_pos, w)
	aim_yaw = lerp_angle(aim_yaw, net_target_yaw, w)
	visual.rotation.y = aim_yaw
	if flashlight:
		flashlight.rotation = Vector3(deg_to_rad(-8.0), aim_yaw, 0.0)
	_firing_anim_t = maxf(_firing_anim_t - delta, 0.0)
	_hit_t = maxf(_hit_t - delta, 0.0)
