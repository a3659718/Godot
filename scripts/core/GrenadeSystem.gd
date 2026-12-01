class_name GrenadeSystem
extends Node3D
## Pooled grenades + explosions (also used by explosive barrels).
## Grenades bounce off the world with a ray per step and explode after a fuse.
## Explosion damage falls off with distance and needs line of sight (walls/crates protect you).

signal exploded(position: Vector3, radius: float)

const GRAVITY := 18.0
const FUSE := 1.6
const POOL := 12
const FX_POOL := 6
const BLAST_RADIUS := 4.0
const BLAST_DAMAGE := 95


class PooledGrenade:
	var node: Node3D
	var position: Vector3
	var velocity: Vector3
	var fuse: float
	var owner_id: int
	var owner_team: int
	var visual_only: bool
	var active: bool


var _grenades: Array[PooledGrenade] = []
var _fx: Array[MeshInstance3D] = []
var _fx_t: PackedFloat32Array = PackedFloat32Array()
var _fx_cursor: int = 0
var _light: OmniLight3D
var _light_t: float = 0.0
var _ray: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.new()
var _los: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.new()
var _headless: bool = false


func _ready() -> void:
	add_to_group("grenade_system")
	top_level = true
	global_transform = Transform3D.IDENTITY
	_headless = GameState.is_dedicated_server
	_ray.collision_mask = Soldier.LAYER_WORLD
	_los.collision_mask = Soldier.LAYER_WORLD
	var scene := CharacterVisual.get_scene("res://assets/props/adventure/smokebomb.gltf")
	for i in POOL:
		var g := PooledGrenade.new()
		g.node = scene.instantiate() as Node3D
		g.node.scale = Vector3.ONE * 0.9
		g.node.visible = false
		add_child(g.node)
		_grenades.append(g)
	if _headless:
		return
	var sphere := SphereMesh.new()
	sphere.radius = 1.0
	sphere.height = 2.0
	sphere.radial_segments = 16
	sphere.rings = 8
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.albedo_color = Color(1.0, 0.55, 0.15, 0.85)
	for i in FX_POOL:
		var mi := MeshInstance3D.new()
		mi.mesh = sphere
		mi.material_override = mat.duplicate()
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.visible = false
		add_child(mi)
		_fx.append(mi)
		_fx_t.append(0.0)
	_light = OmniLight3D.new()
	_light.light_color = Color(1.0, 0.6, 0.25)
	_light.omni_range = 9.0
	_light.visible = false
	add_child(_light)


func throw_grenade(origin: Vector3, velocity: Vector3, owner_id: int, owner_team: int, visual_only: bool = false) -> void:
	for g in _grenades:
		if g.active:
			continue
		g.active = true
		g.position = origin
		g.velocity = velocity
		g.fuse = FUSE
		g.owner_id = owner_id
		g.owner_team = owner_team
		g.visual_only = visual_only
		g.node.position = origin
		g.node.visible = not _headless
		return


func _physics_process(delta: float) -> void:
	var space: PhysicsDirectSpaceState3D = null
	for g in _grenades:
		if not g.active:
			continue
		if space == null:
			space = get_world_3d().direct_space_state
		g.velocity.y -= GRAVITY * delta
		var next := g.position + g.velocity * delta
		_ray.from = g.position
		_ray.to = next
		var hit := space.intersect_ray(_ray)
		if not hit.is_empty():
			var n: Vector3 = hit["normal"]
			g.position = (hit["position"] as Vector3) + n * 0.06
			g.velocity = g.velocity.bounce(n) * 0.42
			if n.y > 0.7 and g.velocity.length() < 1.2:
				g.velocity = Vector3.ZERO
		else:
			g.position = next
		g.node.position = g.position
		g.node.rotate_x(delta * 9.0)
		g.fuse -= delta
		if g.fuse <= 0.0:
			g.active = false
			g.node.visible = false
			if not g.visual_only:
				explode(g.position, BLAST_RADIUS, BLAST_DAMAGE, g.owner_id, g.owner_team, true)


## Damages every soldier / barrel in range with line of sight. `authority` = apply damage.
## owner_team = -999 means "hurts everyone" (barrels).
func explode(pos: Vector3, radius: float, damage: int, owner_id: int, owner_team: int, authority: bool) -> void:
	play_explosion_fx(pos, radius)
	exploded.emit(pos, radius)
	if not authority:
		return
	var space := get_world_3d().direct_space_state
	for node in get_tree().get_nodes_in_group("soldiers"):
		var s := node as Soldier
		if s == null or s.is_dead:
			continue
		var is_self := s.soldier_id == owner_id
		if not is_self and owner_team != -999 and s.team == owner_team and not s.friendly_fire:
			continue
		var target := s.global_position + Vector3(0, 0.9, 0)
		var d := pos.distance_to(target)
		if d > radius:
			continue
		_los.from = pos + Vector3(0, 0.3, 0)
		_los.to = target
		if not space.intersect_ray(_los).is_empty():
			continue
		var dmg := int(damage * (1.0 - 0.7 * d / radius))
		if is_self:
			dmg = int(dmg * 0.5)
		s.take_damage(dmg, (target - pos).normalized(), owner_id)
	for node in get_tree().get_nodes_in_group("barrels"):
		var b := node as ExplosiveBarrel
		if b and not b.is_dead and pos.distance_to(b.global_position) < radius * 0.9:
			b.call_deferred("take_damage", 999, Vector3.ZERO, owner_id)


func play_explosion_fx(pos: Vector3, radius: float) -> void:
	Audio.play_at("explosion", pos, 45.0)
	Audio.play_at("debris", pos, 30.0)
	if _headless:
		return
	var mi := _fx[_fx_cursor]
	_fx_t[_fx_cursor] = 0.45
	_fx_cursor = (_fx_cursor + 1) % FX_POOL
	mi.position = pos + Vector3(0, 0.4, 0)
	mi.scale = Vector3.ONE * 0.3
	mi.set_meta("radius", radius)
	mi.visible = true
	_light.position = pos + Vector3(0, 1.0, 0)
	_light.light_energy = 8.0
	_light.visible = true
	_light_t = 0.35


func _process(delta: float) -> void:
	if _headless:
		return
	for i in _fx.size():
		if _fx_t[i] <= 0.0:
			continue
		_fx_t[i] -= delta
		var mi := _fx[i]
		var k := 1.0 - _fx_t[i] / 0.45
		var r: float = mi.get_meta("radius", 4.0)
		mi.scale = Vector3.ONE * lerpf(0.3, r * 0.75, sqrt(k))
		(mi.material_override as StandardMaterial3D).albedo_color.a = 0.85 * (1.0 - k)
		if _fx_t[i] <= 0.0:
			mi.visible = false
	if _light_t > 0.0:
		_light_t -= delta
		_light.light_energy = 8.0 * maxf(_light_t / 0.35, 0.0)
		if _light_t <= 0.0:
			_light.visible = false
