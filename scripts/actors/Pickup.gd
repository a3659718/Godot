class_name Pickup
extends Area3D
## Floating, spinning item. Only the authority (offline game or online server) hands out items.
## Types: medkit, armor, ammo, grenade, smg, shotgun, rifle

signal picked(pickup: Pickup, soldier: Soldier)
signal state_changed(pickup: Pickup, active: bool)

const TYPES := {
	"medkit": {"label": "MEDKIT", "color": Color(1.0, 0.3, 0.3)},
	"armor": {"label": "ARMOR", "color": Color(0.35, 0.65, 1.0)},
	"ammo": {"label": "AMMO", "color": Color(0.95, 0.85, 0.3)},
	"grenade": {"label": "GRENADE", "color": Color(1.0, 0.55, 0.15)},
	"smg": {"label": "SMG", "color": Color(0.5, 0.9, 1.0), "weapon": WeaponDB.SMG},
	"shotgun": {"label": "SCATTER", "color": Color(1.0, 0.6, 0.25), "weapon": WeaponDB.SHOTGUN},
	"rifle": {"label": "RAIL RIFLE", "color": Color(0.75, 0.55, 1.0), "weapon": WeaponDB.RIFLE},
}

var pickup_type: String = "medkit"
var pickup_index: int = 0
var respawn_time: float = 0.0  # 0 = never respawns
var authority: bool = true
var active: bool = true

var _visual: Node3D
var _ring: MeshInstance3D
var _respawn_t: float = 0.0
var _time: float = 0.0


func _ready() -> void:
	add_to_group("pickups")
	collision_layer = 0
	collision_mask = Soldier.LAYER_PLAYERS
	monitorable = false
	monitoring = authority
	var cs := CollisionShape3D.new()
	var sph := SphereShape3D.new()
	sph.radius = 0.75
	cs.shape = sph
	cs.position.y = 0.6
	add_child(cs)
	body_entered.connect(_on_body_entered)
	_time = randf() * 3.0
	_build_visual()


func _build_visual() -> void:
	var info: Dictionary = TYPES.get(pickup_type, TYPES["medkit"])
	var color: Color = info["color"]
	_visual = Node3D.new()
	_visual.position.y = 0.6
	add_child(_visual)
	match pickup_type:
		"medkit":
			_box(Vector3(0.5, 0.3, 0.36), Vector3.ZERO, Color(0.95, 0.95, 0.95))
			_box(Vector3(0.3, 0.08, 0.37), Vector3(0, 0, 0.01), Color(0.9, 0.1, 0.1))
			_box(Vector3(0.09, 0.26, 0.37), Vector3(0, 0, 0.01), Color(0.9, 0.1, 0.1))
		"ammo":
			_box(Vector3(0.55, 0.3, 0.32), Vector3.ZERO, Color(0.28, 0.35, 0.2))
			_box(Vector3(0.56, 0.07, 0.33), Vector3(0, 0.05, 0), Color(0.95, 0.8, 0.2))
		"armor":
			var shield := CharacterVisual.get_scene("res://assets/props/adventure/shield_badge_color.gltf").instantiate() as Node3D
			shield.scale = Vector3.ONE * 0.55
			_visual.add_child(shield)
		"grenade":
			var bomb := CharacterVisual.get_scene("res://assets/props/adventure/smokebomb.gltf").instantiate() as Node3D
			bomb.scale = Vector3.ONE * 1.4
			_visual.add_child(bomb)
		_:
			var def := WeaponDB.get_def(int(info["weapon"]))
			var gun := CharacterVisual.get_scene(def["model"]).instantiate() as Node3D
			gun.scale = Vector3.ONE * float(def["model_scale"]) * 1.5
			gun.position = Vector3(0, -0.2, 0)
			_visual.add_child(gun)
	# Glowing ground ring in the item's color (unshaded, so it reads in the dark tunnel too).
	_ring = MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 0.42
	torus.outer_radius = 0.5
	torus.rings = 24
	torus.ring_segments = 6
	_ring.mesh = torus
	var rm := StandardMaterial3D.new()
	rm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	rm.albedo_color = color
	_ring.material_override = rm
	_ring.position.y = 0.05
	_ring.scale = Vector3(1, 0.2, 1)
	_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_ring)
	var label := Label3D.new()
	label.text = tr(info["label"])
	label.font = UITheme.font()
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.pixel_size = 0.004
	label.font_size = 36
	label.outline_size = 8
	label.modulate = color
	label.position.y = 1.25
	_visual.add_child(label)
	label.position = Vector3(0, 0.65, 0)


func _box(size: Vector3, pos: Vector3, color: Color) -> void:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = 0.6
	mi.material_override = m
	mi.position = pos
	_visual.add_child(mi)


func _process(delta: float) -> void:
	if not active:
		if authority and respawn_time > 0.0:
			_respawn_t -= delta
			if _respawn_t <= 0.0:
				set_active(true)
		return
	_time += delta
	_visual.rotation.y += delta * 1.6
	_visual.position.y = 0.6 + sin(_time * 2.5) * 0.08


func _on_body_entered(body: Node3D) -> void:
	if not active or not authority:
		return
	var s := body as Soldier
	if s == null or s.is_dead or not s.is_player:
		return
	if try_apply(s):
		set_active(false)
		_respawn_t = respawn_time
		picked.emit(self, s)


func try_apply(s: Soldier) -> bool:
	match pickup_type:
		"medkit":
			return s.heal(40)
		"armor":
			return s.add_armor(50)
		"ammo":
			s.add_ammo_all()
			return true
		"grenade":
			return s.add_grenade(1)
		_:
			s.give_weapon(int(TYPES[pickup_type]["weapon"]))
			return true


func set_active(on: bool) -> void:
	if on == active and visible == on:
		return
	active = on
	visible = on
	state_changed.emit(self, on)
	if on and authority:
		# Someone may be standing on it already.
		for b in get_overlapping_bodies():
			_on_body_entered(b)
			if not active:
				break
