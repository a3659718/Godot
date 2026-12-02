class_name CharacterVisual
extends Node3D
## Animated KayKit character with a Kenney blaster in its right hand.
##
## Animation is layered with an AnimationTree built in code:
##   lower body (legs) : Idle / Running / Dodge / Death / Cheer   (cross-faded transition)
##   upper body (torso): aim / shoot / reload / throw / hit        (cross-faded transition)
## A Blend2 node filtered on the upper-body bones mixes the two, so characters can run
## and shoot at the same time.

const MODEL_SCALE := 0.8
const SKELETON_PATH := "Rig/Skeleton3D"
## KayKit models ship with their own props (crossbows, axes, shields...). Keep only clothing.
const KEEP_ATTACHMENT_KEYWORDS: PackedStringArray = ["Cape", "Hat", "Helmet", "Hood", "Cloak"]
const LOOPING: PackedStringArray = ["Idle", "Running_A", "Running_B", "Walking_A", "Walking_Backwards",
	"1H_Ranged_Aiming", "1H_Ranged_Shooting", "2H_Ranged_Aiming", "2H_Ranged_Shooting", "Cheer",
	"Running_Strafe_Left", "Running_Strafe_Right", "Unarmed_Idle"]

const LOWER_STATES := {
	"idle": "Idle", "run": "Running_A", "back": "Walking_Backwards", "dodge": "Dodge_Forward",
	"death": "Death_A", "cheer": "Cheer",
}
const UPPER_STATES := {
	"aim1": "1H_Ranged_Aiming", "shoot1": "1H_Ranged_Shooting", "reload1": "1H_Ranged_Reload",
	"aim2": "2H_Ranged_Aiming", "shoot2": "2H_Ranged_Shooting", "reload2": "2H_Ranged_Reload",
	"throw": "Throw", "hit": "Hit_A",
}

## Weapon placement relative to the hand slot bone (tuned for the KayKit rig + Kenney blasters).
@export var weapon_offset_position: Vector3 = Vector3(0.0, 0.0, 0.0)
@export var weapon_offset_rotation_degrees: Vector3 = Vector3(0.0, -90.0, 0.0)

var character_name: String = ""
var model: Node3D
var skeleton: Skeleton3D
var anim_player: AnimationPlayer
var anim_tree: AnimationTree
var muzzle: Marker3D

var _weapon_attach: BoneAttachment3D
var _weapon_node: Node3D
var _weapon_index: int = -1
var _meshes: Array[GeometryInstance3D] = []
var _lower_state: String = ""
var _upper_state: String = ""
var _upper_blend: float = 1.0
var _upper_blend_target: float = 1.0
var _flash_timer: float = 0.0
var _tint_overlay: Material

static var _flash_material: StandardMaterial3D
static var _weapon_tints: Dictionary = {}
static var _scene_cache: Dictionary = {}


static func get_scene(path: String) -> PackedScene:
	if not _scene_cache.has(path):
		_scene_cache[path] = load(path)
	return _scene_cache[path]


## Gives this character a colour variant (used to tell many bots / enemies apart).
func set_tint(color: Color) -> void:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(color, 0.32)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_tint_overlay = m
	for mesh in _meshes:
		if is_instance_valid(mesh):
			mesh.material_overlay = m


func setup(character: String) -> void:
	character_name = character
	model = get_scene("res://assets/characters/%s.glb" % character).instantiate() as Node3D
	model.scale = Vector3.ONE * MODEL_SCALE
	model.rotation.y = PI  # KayKit characters face +Z; gameplay forward is -Z
	add_child(model)
	skeleton = model.get_node(SKELETON_PATH) as Skeleton3D
	anim_player = model.get_node("AnimationPlayer") as AnimationPlayer

	for child in skeleton.get_children():
		if child is BoneAttachment3D:
			var keep := false
			for k in KEEP_ATTACHMENT_KEYWORDS:
				if String(child.name).contains(k):
					keep = true
			if not keep:
				skeleton.remove_child(child)
				child.free()
	for node in model.find_children("*", "MeshInstance3D", true, false):
		_meshes.append(node as GeometryInstance3D)

	_ensure_loops()
	_build_anim_tree()

	_weapon_attach = BoneAttachment3D.new()
	_weapon_attach.bone_name = "handslot.r"
	skeleton.add_child(_weapon_attach)

	if _flash_material == null:
		_flash_material = StandardMaterial3D.new()
		_flash_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_flash_material.albedo_color = Color(1, 1, 1, 0.75)
		_flash_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA


func _ensure_loops() -> void:
	for anim_name in LOOPING:
		if anim_player.has_animation(anim_name):
			var a := anim_player.get_animation(anim_name)
			if a.loop_mode != Animation.LOOP_LINEAR:
				a.loop_mode = Animation.LOOP_LINEAR


func _build_anim_tree() -> void:
	var bt := AnimationNodeBlendTree.new()
	var lower := AnimationNodeTransition.new()
	lower.xfade_time = 0.15
	for state in LOWER_STATES:
		lower.add_input(state)
		var n := AnimationNodeAnimation.new()
		n.animation = LOWER_STATES[state]
		bt.add_node("l_" + state, n)
	var upper := AnimationNodeTransition.new()
	upper.xfade_time = 0.12
	for state in UPPER_STATES:
		upper.add_input(state)
		var n := AnimationNodeAnimation.new()
		n.animation = UPPER_STATES[state]
		bt.add_node("u_" + state, n)
	bt.add_node("lower", lower)
	bt.add_node("upper", upper)
	var i := 0
	for state in LOWER_STATES:
		bt.connect_node("lower", i, "l_" + state)
		i += 1
	i = 0
	for state in UPPER_STATES:
		bt.connect_node("upper", i, "u_" + state)
		i += 1

	var mix := AnimationNodeBlend2.new()
	mix.filter_enabled = true
	var chest := skeleton.find_bone("chest")
	for b in skeleton.get_bone_count():
		var bone_name := skeleton.get_bone_name(b)
		if _is_descendant(b, chest) or bone_name.begins_with("handIK") or bone_name.begins_with("elbowIK"):
			mix.set_filter_path(NodePath("%s:%s" % [SKELETON_PATH, bone_name]), true)
	bt.add_node("mix", mix)
	bt.connect_node("mix", 0, "lower")
	bt.connect_node("mix", 1, "upper")
	bt.connect_node("output", 0, "mix")

	anim_tree = AnimationTree.new()
	anim_tree.tree_root = bt
	model.add_child(anim_tree)
	anim_tree.anim_player = anim_tree.get_path_to(anim_player)
	anim_tree.active = true
	_set_lower("idle")
	_set_upper("aim1")
	anim_tree.set("parameters/mix/blend_amount", 1.0)


func _is_descendant(bone: int, ancestor: int) -> bool:
	var b := bone
	while b != -1:
		if b == ancestor:
			return true
		b = skeleton.get_bone_parent(b)
	return false


func _set_lower(state: String) -> void:
	if state == _lower_state:
		return
	_lower_state = state
	anim_tree.set("parameters/lower/transition_request", state)


func _set_upper(state: String) -> void:
	if state == _upper_state:
		return
	_upper_state = state
	anim_tree.set("parameters/upper/transition_request", state)


## Replays a one-shot upper-body animation (throw / hit) even if it is already the current state.
func play_upper_oneshot(state: String) -> void:
	_upper_state = ""
	_set_upper(state)
	anim_tree.set("parameters/upper/transition_request", state)


func set_weapon(index: int) -> void:
	if index == _weapon_index:
		return
	_weapon_index = index
	if _weapon_node:
		_weapon_node.queue_free()
		_weapon_node = null
	if index < 0:
		return
	var def := WeaponDB.get_def(index)
	_weapon_node = get_scene(def["model"]).instantiate() as Node3D
	var s: float = def["model_scale"] / MODEL_SCALE
	_weapon_node.scale = Vector3.ONE * s
	_weapon_node.position = weapon_offset_position
	_weapon_node.rotation_degrees = weapon_offset_rotation_degrees
	_weapon_attach.add_child(_weapon_node)
	var tint: Color = def["tint"]
	if tint != Color(1, 1, 1):
		var mat := _tint_material(tint)
		for m in _weapon_node.find_children("*", "MeshInstance3D", true, false):
			(m as MeshInstance3D).material_overlay = mat
	muzzle = Marker3D.new()
	muzzle.position = Vector3(0, 0.25, -0.75)  # front of the Kenney blaster in its own units
	_weapon_node.add_child(muzzle)


static func _tint_material(tint: Color) -> StandardMaterial3D:
	if not _weapon_tints.has(tint):
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(tint, 0.55)
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_weapon_tints[tint] = m
	return _weapon_tints[tint]


func get_muzzle_position() -> Vector3:
	if muzzle and is_instance_valid(muzzle):
		return muzzle.global_position
	return global_position + Vector3(0, 1.0, 0)


func flash_hit() -> void:
	_flash_timer = 0.08
	for m in _meshes:
		if is_instance_valid(m):
			m.material_overlay = _flash_material


## Called every frame by the Soldier with its current state.
func update_state(delta: float, s: Dictionary) -> void:
	if s.get("dead", false):
		_set_lower("death")
		_upper_blend_target = 0.0
	elif s.get("cheer", false):
		_set_lower("cheer")
		_upper_blend_target = 0.0
	elif s.get("dashing", false):
		_set_lower("dodge")
		_upper_blend_target = 0.0
	else:
		var speed: float = s.get("speed", 0.0)
		if speed > 0.6:
			_set_lower("back" if s.get("backwards", false) else "run")
		else:
			_set_lower("idle")
		_upper_blend_target = 1.0
		var two: bool = s.get("two_handed", false)
		var suffix := "2" if two else "1"
		if s.get("throwing", false):
			_set_upper("throw")
		elif s.get("hit", false):
			_set_upper("hit")
		elif s.get("reloading", false):
			_set_upper("reload" + suffix)
		elif s.get("firing", false):
			_set_upper("shoot" + suffix)
		else:
			_set_upper("aim" + suffix)
	_upper_blend = move_toward(_upper_blend, _upper_blend_target, delta * 6.0)
	anim_tree.set("parameters/mix/blend_amount", _upper_blend)

	if _flash_timer > 0.0:
		_flash_timer -= delta
		if _flash_timer <= 0.0:
			for m in _meshes:
				if is_instance_valid(m):
					m.material_overlay = _tint_overlay
