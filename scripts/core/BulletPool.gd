class_name BulletPool
extends Node3D
## Zero-allocation projectile + muzzle-flash pool.
##
## - All tracer nodes are created once in _ready() and recycled (no instantiate/queue_free at runtime).
## - Every bullet is moved in ONE _physics_process loop with a ray cast per step, so fast bullets
##   never tunnel through thin geometry.
## - Active bullets live in indices [0, _active_count); releasing swaps with the last active slot.
## - The collision mask passed by the shooter decides who can be hit (no friendly fire in campaign).
## - visual_only bullets (online clients) only collide with the world and never apply damage.
## Hit targets need `take_damage(amount: int, hit_direction: Vector3, attacker_id: int)`.

signal hit_confirmed(shooter_id: int, target: Node, killed: bool)

const LAYER_WORLD := 1

@export var pool_size: int = 160
@export var flash_pool_size: int = 24
@export var bullet_lifetime: float = 1.1
@export var tracer_length: float = 0.55
@export var tracer_thickness: float = 0.05
@export var muzzle_flash_size: float = 0.42
@export var impact_flash_size: float = 0.22
@export var flash_duration: float = 0.05
@export var use_flash_light: bool = true
@export var flash_light_energy: float = 3.0


class PooledBullet:
	var node: MeshInstance3D
	var position: Vector3
	var velocity: Vector3
	var direction: Vector3
	var damage: int
	var life: float
	var mask: int
	var shooter_id: int
	var visual_only: bool


var _bullets: Array[PooledBullet] = []
var _active_count: int = 0
var _flashes: Array[MeshInstance3D] = []
var _flash_timers: PackedFloat32Array = PackedFloat32Array()
var _flash_cursor: int = 0
var _active_flashes: int = 0
var _flash_light: OmniLight3D
var _flash_light_timer: float = 0.0
var _ray: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.new()
var _tracer_materials: Dictionary = {}
var _impact_material: StandardMaterial3D
var _muzzle_material: StandardMaterial3D
var _dropped_shots: int = 0
var _headless: bool = false


func _ready() -> void:
	add_to_group("bullet_pool")
	top_level = true
	global_transform = Transform3D.IDENTITY
	_headless = GameState.is_dedicated_server
	_ray.collide_with_areas = false
	_ray.collide_with_bodies = true
	_build_bullets()
	_build_flashes()


func _build_bullets() -> void:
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
	var tex := load("res://assets/sprites/burst.png") as Texture2D
	_muzzle_material = StandardMaterial3D.new()
	_muzzle_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_muzzle_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_muzzle_material.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_muzzle_material.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	_muzzle_material.billboard_keep_scale = true  # otherwise billboards ignore the flash size
	_muzzle_material.albedo_texture = tex
	_muzzle_material.albedo_color = Color(1.0, 0.8, 0.4)
	_impact_material = _muzzle_material.duplicate() as StandardMaterial3D
	_impact_material.albedo_color = Color(1.0, 0.95, 0.8)
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE
	_flashes.resize(flash_pool_size)
	_flash_timers.resize(flash_pool_size)
	for i in flash_pool_size:
		var mi := MeshInstance3D.new()
		mi.mesh = quad
		mi.material_override = _muzzle_material
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.visible = false
		add_child(mi)
		_flashes[i] = mi
		_flash_timers[i] = 0.0
	if use_flash_light and not _headless:
		_flash_light = OmniLight3D.new()
		_flash_light.light_color = Color(1.0, 0.75, 0.4)
		_flash_light.omni_range = 4.5
		_flash_light.shadow_enabled = false
		_flash_light.light_energy = 0.0
		_flash_light.visible = false
		add_child(_flash_light)


func _tracer_material(color: Color) -> StandardMaterial3D:
	if not _tracer_materials.has(color):
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.albedo_color = color
		_tracer_materials[color] = m
	return _tracer_materials[color]


## Fires a pooled bullet. Returns false if the pool is exhausted (shot dropped, nothing allocated).
## flash_pos = Vector3.INF skips the muzzle flash (used for extra shotgun pellets).
func fire(origin: Vector3, direction: Vector3, speed: float, damage: int, mask: int, shooter_id: int,
		color: Color, visual_only: bool = false, flash_pos: Vector3 = Vector3.INF) -> bool:
	if flash_pos != Vector3.INF:
		spawn_flash(flash_pos, muzzle_flash_size, true, false)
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
	b.mask = LAYER_WORLD if visual_only else mask
	b.shooter_id = shooter_id
	b.visual_only = visual_only
	b.node.material_override = _tracer_material(color)
	b.node.global_transform = Transform3D(Basis.looking_at(direction, Vector3.UP), origin)
	b.node.visible = not _headless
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
			if not b.visual_only and collider and collider.has_method("take_damage"):
				var was_alive: bool = not bool(collider.get("is_dead")) if "is_dead" in collider else true
				collider.call("take_damage", b.damage, b.direction, b.shooter_id)
				var now_dead: bool = bool(collider.get("is_dead")) if "is_dead" in collider else false
				hit_confirmed.emit(b.shooter_id, collider as Node, was_alive and now_dead)
			spawn_flash(hit["position"], impact_flash_size, false, true)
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


## Ring-buffer flash (muzzle or impact). The oldest flash is reused when all are busy.
func spawn_flash(at: Vector3, flash_size: float, with_light: bool, impact: bool) -> void:
	if _headless:
		return
	var idx := _flash_cursor
	_flash_cursor = (_flash_cursor + 1) % flash_pool_size
	var mi := _flashes[idx]
	if _flash_timers[idx] <= 0.0:
		_active_flashes += 1
	_flash_timers[idx] = flash_duration
	mi.material_override = _impact_material if impact else _muzzle_material
	mi.position = at
	mi.scale = Vector3.ONE * flash_size * randf_range(0.8, 1.25)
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


func get_dropped_shots() -> int:
	return _dropped_shots
