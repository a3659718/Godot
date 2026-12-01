class_name BulletPool
extends Node3D
## Zero-allocation projectile + muzzle-flash pool.
##
## - All bullet nodes are created once in _ready() and recycled (no instantiate/queue_free at runtime).
## - Bullets are plain MeshInstance3D tracers moved centrally in ONE _physics_process loop
##   (no per-bullet scripts / callbacks), using a ray cast per step so fast bullets never tunnel.
## - Active bullets live in indices [0, _active_count); releasing swaps with the last active slot.
## - Team filtering is done with collision masks, so bullets never hit their own side.
## Hit targets only need a `take_damage(amount: int, hit_direction: Vector3)` method.

enum Team { PLAYER, ENEMY }

const LAYER_WORLD := 1
const LAYER_PLAYER := 2
const LAYER_ENEMY := 4

@export var pool_size: int = 128
@export var flash_pool_size: int = 24
@export var bullet_lifetime: float = 1.2
@export var tracer_length: float = 0.5
@export var tracer_thickness: float = 0.05
@export var muzzle_flash_size: float = 0.45
@export var impact_flash_size: float = 0.25
@export var flash_duration: float = 0.05
## One shared non-shadow OmniLight3D that pops at the latest muzzle flash (dramatic in tunnels).
@export var use_flash_light: bool = true
@export var flash_light_energy: float = 3.0
@export var player_tracer_color: Color = Color(1.0, 0.85, 0.4)
@export var enemy_tracer_color: Color = Color(1.0, 0.25, 0.15)


class PooledBullet:
	var node: MeshInstance3D
	var position: Vector3
	var velocity: Vector3
	var direction: Vector3
	var damage: int
	var life: float
	var mask: int


var _bullets: Array[PooledBullet] = []
var _active_count: int = 0
var _flashes: Array[MeshInstance3D] = []
var _flash_timers: PackedFloat32Array = PackedFloat32Array()
var _flash_cursor: int = 0
var _active_flashes: int = 0
var _flash_light: OmniLight3D
var _flash_light_timer: float = 0.0
var _ray: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.new()
var _player_material: StandardMaterial3D
var _enemy_material: StandardMaterial3D
var _dropped_shots: int = 0


func _ready() -> void:
	# Bullet positions are written directly as world positions.
	top_level = true
	global_transform = Transform3D.IDENTITY
	_ray.collide_with_areas = false
	_ray.collide_with_bodies = true
	_build_bullets()
	_build_flashes()


func _build_bullets() -> void:
	_player_material = _make_unshaded(player_tracer_color, false)
	_enemy_material = _make_unshaded(enemy_tracer_color, false)
	var mesh := BoxMesh.new()
	mesh.size = Vector3(tracer_thickness, tracer_thickness, tracer_length)
	_bullets.resize(pool_size)
	for i in pool_size:
		var b := PooledBullet.new()
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.visible = false
		add_child(mi)
		b.node = mi
		_bullets[i] = b


func _build_flashes() -> void:
	var flash_mesh := SphereMesh.new()  # low-poly additive blob
	flash_mesh.radius = 0.5
	flash_mesh.height = 1.0
	flash_mesh.radial_segments = 8
	flash_mesh.rings = 4
	var flash_mat := _make_unshaded(Color(1.0, 0.8, 0.35, 0.9), true)
	_flashes.resize(flash_pool_size)
	_flash_timers.resize(flash_pool_size)
	for i in flash_pool_size:
		var mi := MeshInstance3D.new()
		mi.mesh = flash_mesh
		mi.material_override = flash_mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.visible = false
		add_child(mi)
		_flashes[i] = mi
		_flash_timers[i] = 0.0
	if use_flash_light:
		_flash_light = OmniLight3D.new()
		_flash_light.light_color = Color(1.0, 0.75, 0.4)
		_flash_light.omni_range = 4.5
		_flash_light.shadow_enabled = false
		_flash_light.light_energy = 0.0
		_flash_light.visible = false
		add_child(_flash_light)


func _make_unshaded(color: Color, additive: bool) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = color
	if additive:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	return m


## Fires a pooled bullet. Returns false if the pool is exhausted (shot is dropped, nothing allocated).
func fire(origin: Vector3, direction: Vector3, speed: float, damage: int, team: Team) -> bool:
	if _active_count >= pool_size:
		_dropped_shots += 1
		return false
	var b := _bullets[_active_count]
	_active_count += 1
	b.position = origin
	b.direction = direction
	b.velocity = direction * speed
	b.damage = damage
	b.life = bullet_lifetime
	b.mask = LAYER_WORLD | (LAYER_ENEMY if team == Team.PLAYER else LAYER_PLAYER)
	b.node.material_override = _player_material if team == Team.PLAYER else _enemy_material
	b.node.global_transform = Transform3D(Basis.looking_at(direction, Vector3.UP), origin)
	b.node.visible = true
	spawn_flash(origin, muzzle_flash_size, true)
	return true


func _physics_process(delta: float) -> void:
	if _active_count == 0:
		return
	var space := get_world_3d().direct_space_state
	var i := _active_count - 1
	while i >= 0:
		var b := _bullets[i]
		var next := b.position + b.velocity * delta
		_ray.from = b.position
		_ray.to = next
		_ray.collision_mask = b.mask
		var hit := space.intersect_ray(_ray)
		if not hit.is_empty():
			var collider: Object = hit["collider"]
			if collider and collider.has_method("take_damage"):
				collider.call("take_damage", b.damage, b.direction)
			spawn_flash(hit["position"], impact_flash_size, false)
			_release(i)
		else:
			b.life -= delta
			if b.life <= 0.0:
				_release(i)
			else:
				b.position = next
				b.node.position = next
		i -= 1


func _release(index: int) -> void:
	var b := _bullets[index]
	b.node.visible = false
	var last := _active_count - 1
	if index != last:
		_bullets[index] = _bullets[last]
		_bullets[last] = b
	_active_count = last


## Ring-buffer flash (muzzle or impact). Oldest flash is reused when all are busy.
func spawn_flash(at: Vector3, flash_size: float, with_light: bool) -> void:
	var idx := _flash_cursor
	_flash_cursor = (_flash_cursor + 1) % flash_pool_size
	var mi := _flashes[idx]
	if _flash_timers[idx] <= 0.0:
		_active_flashes += 1
	_flash_timers[idx] = flash_duration
	mi.position = at
	mi.scale = Vector3.ONE * flash_size
	mi.visible = true
	if with_light and _flash_light:
		_flash_light.position = at
		_flash_light.light_energy = flash_light_energy
		_flash_light.visible = true
		_flash_light_timer = flash_duration * 1.5


func _process(delta: float) -> void:
	if _flash_light_timer > 0.0:
		_flash_light_timer -= delta
		if _flash_light_timer <= 0.0:
			_flash_light.visible = false
	if _active_flashes == 0:
		return
	for i in flash_pool_size:
		var t := _flash_timers[i]
		if t <= 0.0:
			continue
		t -= delta
		_flash_timers[i] = t
		if t <= 0.0:
			_flashes[i].visible = false
			_active_flashes -= 1


func get_active_count() -> int:
	return _active_count
