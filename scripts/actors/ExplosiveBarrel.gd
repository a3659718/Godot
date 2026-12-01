class_name ExplosiveBarrel
extends StaticBody3D
## Red barrel that blows up when shot (chain reactions included). Blocks movement and bullets.

signal destroyed(barrel: ExplosiveBarrel, attacker_id: int)

const HEIGHT := 1.1
const RADIUS := 0.42

var barrel_index: int = 0
var max_hp: int = 20
var hp: int = 20
var is_dead: bool = false
var authority: bool = true

var _model: Node3D
var _shape: CollisionShape3D

static var _red: StandardMaterial3D


func _ready() -> void:
	add_to_group("barrels")
	collision_layer = Soldier.LAYER_WORLD
	collision_mask = 0
	_shape = CollisionShape3D.new()
	var cyl := CylinderShape3D.new()
	cyl.radius = RADIUS
	cyl.height = HEIGHT
	_shape.shape = cyl
	_shape.position.y = HEIGHT * 0.5
	add_child(_shape)
	if _red == null:
		_red = StandardMaterial3D.new()
		_red.albedo_color = Color(0.85, 0.12, 0.08)
		_red.roughness = 0.5
		_red.metallic = 0.3
	_model = CharacterVisual.get_scene("res://assets/props/prototype/Barrel_A.gltf").instantiate() as Node3D
	_model.scale = Vector3(0.85, 1.1, 0.85)
	_model.position.y = 0.55
	add_child(_model)
	for m in _model.find_children("*", "MeshInstance3D", true, false):
		(m as MeshInstance3D).material_override = _red
	var stripe := MeshInstance3D.new()
	var tm := CylinderMesh.new()
	# In the model's local units (barrel radius 0.5, height 1.0, centered on the origin).
	tm.top_radius = 0.52
	tm.bottom_radius = 0.52
	tm.height = 0.1
	stripe.mesh = tm
	var ym := StandardMaterial3D.new()
	ym.albedo_color = Color(1.0, 0.85, 0.1)
	stripe.material_override = ym
	stripe.position.y = 0.18
	_model.add_child(stripe)


func take_damage(amount: int, _dir: Vector3 = Vector3.ZERO, attacker_id: int = -1) -> void:
	if is_dead or not authority:
		return
	hp -= amount
	if hp <= 0:
		explode(attacker_id)


func explode(attacker_id: int) -> void:
	if is_dead:
		return
	set_broken(true)
	destroyed.emit(self, attacker_id)
	var gs := get_tree().get_first_node_in_group("grenade_system") as GrenadeSystem
	if gs:
		gs.explode(global_position + Vector3(0, 0.5, 0), 3.8, 85, attacker_id, -999, authority)


func set_broken(broken: bool) -> void:
	is_dead = broken
	hp = 0 if broken else max_hp
	_model.visible = not broken
	_shape.set_deferred("disabled", broken)
