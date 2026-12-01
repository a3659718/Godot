class_name TrainCarBuilder
extends Node3D
## Procedurally builds a low-poly train car along the Z axis from box primitives.
##
## - One StaticBody3D (layer World) holds every collision box -> a single physics body.
## - Seats are drawn with two MultiMeshInstance3D nodes (seat backs + cushions) -> 2 draw calls.
## - Identical BoxMesh resources are shared through a cache.
## - The near (+X, camera-side) wall only renders a low sill so the camera can see inside,
##   but keeps full-height collision.
## - Seats are waist-high (1.0m) and get "cover_point" Marker3Ds on both sides for the AI.
## - Partitions get an automatic SlidingDoor in the aisle.
## - Window panels on the far wall react to the TunnelCycleManager (sky -> dark + passing tunnel lamps).
## Avoid CSG nodes at runtime on mobile: they rebuild meshes on the CPU and cost draw calls.

@export var car_length: float = 40.0
@export var car_width: float = 5.0
@export var wall_height: float = 2.6
@export var wall_thickness: float = 0.2
@export var near_wall_visible_height: float = 0.9
@export var aisle_width: float = 1.6
@export var seat_row_spacing: float = 3.2
@export var seat_back_height: float = 1.0
@export var seat_back_depth: float = 0.3
@export var cushion_height: float = 0.45
@export var cushion_depth: float = 0.6
@export var end_margin: float = 2.5
@export var partition_z_positions: PackedFloat32Array = PackedFloat32Array([0.0])
@export var door_clear_zone: float = 2.0
@export var door_height: float = 2.2
@export var window_spacing: float = 3.2
@export var window_size: Vector2 = Vector2(2.2, 0.9)  # (length along Z, height)

@export_group("Window Colors")
@export var window_day_color: Color = Color(0.75, 0.9, 1.0)
@export var window_tunnel_color: Color = Color(0.02, 0.02, 0.03)
@export var tunnel_lamp_color: Color = Color(1.0, 0.6, 0.25)
@export var tunnel_lamp_interval: float = 0.8

var _body: StaticBody3D
var _mesh_cache: Dictionary = {}
var _mat_floor: StandardMaterial3D
var _mat_wall: StandardMaterial3D
var _mat_seat: StandardMaterial3D
var _mat_cushion: StandardMaterial3D
var _mat_door: StandardMaterial3D
var _mat_window: StandardMaterial3D
var _mat_aisle: StandardMaterial3D
var _tunnel: TunnelCycleManager
var _window_tween: Tween
var _lamp_time: float = 0.0


func _ready() -> void:
	_create_materials()
	_body = StaticBody3D.new()
	_body.name = "CarBody"
	_body.collision_layer = BulletPool.LAYER_WORLD
	_body.collision_mask = 0
	add_child(_body)

	_build_shell()
	_build_seats()
	_build_partitions()
	_build_windows()

	_tunnel = get_tree().get_first_node_in_group("tunnel_cycle") as TunnelCycleManager
	if _tunnel:
		_tunnel.phase_changed.connect(_on_phase_changed)
		_mat_window.albedo_color = window_tunnel_color if _tunnel.is_tunnel() else window_day_color
	set_process(_tunnel != null and _tunnel.is_tunnel())


# ================================================================ BUILD

func _create_materials() -> void:
	_mat_floor = _make_mat(Color(0.22, 0.22, 0.25))
	_mat_wall = _make_mat(Color(0.72, 0.74, 0.7))
	_mat_seat = _make_mat(Color(0.15, 0.3, 0.45))
	_mat_cushion = _make_mat(Color(0.2, 0.38, 0.55))
	_mat_door = _make_mat(Color(0.45, 0.5, 0.55))
	_mat_aisle = _make_mat(Color(0.3, 0.12, 0.12))
	_mat_window = StandardMaterial3D.new()
	_mat_window.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_mat_window.albedo_color = window_day_color


func _make_mat(color: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = 0.9
	return m


func _build_shell() -> void:
	var half_w := car_width * 0.5
	var half_l := car_length * 0.5
	var t := wall_thickness
	# Floor + aisle strip (decor only).
	_add_box(Vector3(car_width, 0.2, car_length), Vector3(0, -0.1, 0), _mat_floor, true, true, false)
	_add_box(Vector3(aisle_width - 0.2, 0.01, car_length - 0.4), Vector3(0, 0.005, 0), _mat_aisle, false, true, false)
	# Far wall (-X): full height.
	_add_box(Vector3(t, wall_height, car_length), Vector3(-half_w - t * 0.5, wall_height * 0.5, 0), _mat_wall)
	# Near wall (+X): full-height collision, low visible sill (camera looks over it).
	_add_box(Vector3(t, wall_height, car_length), Vector3(half_w + t * 0.5, wall_height * 0.5, 0), null, true, false)
	_add_box(Vector3(t, near_wall_visible_height, car_length),
			Vector3(half_w + t * 0.5, near_wall_visible_height * 0.5, 0), _mat_wall, false, true)
	# End walls with decorative (locked) gangway doors.
	for side in [-1.0, 1.0]:
		var z: float = side * (half_l + t * 0.5)
		_add_box(Vector3(car_width + t * 2.0, wall_height, t), Vector3(0, wall_height * 0.5, z), _mat_wall)
		_add_box(Vector3(aisle_width - 0.2, door_height, 0.05),
				Vector3(0, door_height * 0.5, z - side * (t * 0.5 + 0.03)), _mat_door, false, true)


func _build_seats() -> void:
	var side_width := (car_width - aisle_width) * 0.5
	var seat_x := aisle_width * 0.5 + side_width * 0.5
	var back_mesh := _get_box_mesh(Vector3(side_width, seat_back_height, seat_back_depth))
	var cushion_mesh := _get_box_mesh(Vector3(side_width, cushion_height, cushion_depth))
	var back_xforms: Array[Transform3D] = []
	var cushion_xforms: Array[Transform3D] = []
	var cushion_offset := seat_back_depth * 0.5 + cushion_depth * 0.5
	var covers := Node3D.new()
	covers.name = "CoverPoints"
	add_child(covers)

	var z := -car_length * 0.5 + end_margin
	while z <= car_length * 0.5 - end_margin:
		if not _near_partition(z):
			for side in [-1.0, 1.0]:
				var x: float = side * seat_x
				var back_pos := Vector3(x, seat_back_height * 0.5, z)
				var cushion_pos := Vector3(x, cushion_height * 0.5, z + cushion_offset)
				back_xforms.append(Transform3D(Basis.IDENTITY, back_pos))
				cushion_xforms.append(Transform3D(Basis.IDENTITY, cushion_pos))
				_add_box(Vector3(side_width, seat_back_height, seat_back_depth), back_pos, null, true, false)
				_add_box(Vector3(side_width, cushion_height, cushion_depth), cushion_pos, null, true, false)
				# Cover points on both sides of the seat row (AI picks the side facing away from the threat).
				_add_cover_point(covers, Vector3(x, 0, z - seat_back_depth * 0.5 - 0.45))
				_add_cover_point(covers, Vector3(x, 0, z + cushion_offset + cushion_depth * 0.5 + 0.45))
		z += seat_row_spacing

	_add_multimesh("SeatBacks", back_mesh, _mat_seat, back_xforms)
	_add_multimesh("SeatCushions", cushion_mesh, _mat_cushion, cushion_xforms)


func _build_partitions() -> void:
	var door_width := aisle_width - 0.2
	var seg_width := (car_width - door_width) * 0.5
	for pz in partition_z_positions:
		for side in [-1.0, 1.0]:
			var x: float = side * (door_width * 0.5 + seg_width * 0.5)
			# The near-side segment is drawn low like the near wall so it doesn't hide the player.
			var visible_h := wall_height if side < 0.0 else near_wall_visible_height + 0.4
			_add_box(Vector3(seg_width, wall_height, 0.2), Vector3(x, wall_height * 0.5, pz), null, true, false)
			_add_box(Vector3(seg_width, visible_h, 0.2), Vector3(x, visible_h * 0.5, pz), _mat_wall, false, true)
		var door := SlidingDoor.new()
		door.name = "SlidingDoor_%d" % int(pz)
		door.door_width = door_width
		door.door_height = door_height
		door.door_material = _mat_door
		door.position = Vector3(0, 0, pz)
		add_child(door)


func _build_windows() -> void:
	var x := -car_width * 0.5 + 0.02
	var z := -car_length * 0.5 + end_margin
	while z <= car_length * 0.5 - end_margin:
		if not _near_partition(z):
			_add_box(Vector3(0.02, window_size.y, window_size.x), Vector3(x, 1.65, z), _mat_window, false, true, false)
		z += window_spacing


func _near_partition(z: float) -> bool:
	for pz in partition_z_positions:
		if absf(z - pz) < door_clear_zone:
			return true
	return false


# ================================================================ HELPERS

func _get_box_mesh(size: Vector3) -> BoxMesh:
	if _mesh_cache.has(size):
		return _mesh_cache[size]
	var mesh := BoxMesh.new()
	mesh.size = size
	_mesh_cache[size] = mesh
	return mesh


## Adds a box: optional collision (on the shared StaticBody3D) and optional visible mesh.
func _add_box(size: Vector3, pos: Vector3, mat: Material, collide: bool = true,
		show: bool = true, cast_shadow: bool = true) -> void:
	if show:
		var mi := MeshInstance3D.new()
		mi.mesh = _get_box_mesh(size)
		mi.material_override = mat
		mi.position = pos
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if cast_shadow \
				else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_body.add_child(mi)
	if collide:
		var cs := CollisionShape3D.new()
		var shape := BoxShape3D.new()
		shape.size = size
		cs.shape = shape
		cs.position = pos
		_body.add_child(cs)


func _add_multimesh(node_name: String, mesh: Mesh, mat: Material, xforms: Array[Transform3D]) -> void:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = xforms.size()
	for i in xforms.size():
		mm.set_instance_transform(i, xforms[i])
	var mmi := MultiMeshInstance3D.new()
	mmi.name = node_name
	mmi.multimesh = mm
	mmi.material_override = mat
	add_child(mmi)


func _add_cover_point(parent: Node3D, pos: Vector3) -> void:
	var marker := Marker3D.new()
	marker.position = pos
	marker.add_to_group("cover_point")
	parent.add_child(marker)


# ================================================================ TUNNEL VISUALS

func _on_phase_changed(is_tunnel: bool) -> void:
	if _window_tween:
		_window_tween.kill()
	set_process(false)
	_window_tween = create_tween()
	_window_tween.tween_property(_mat_window, "albedo_color",
			window_tunnel_color if is_tunnel else window_day_color, 0.8)
	if is_tunnel:
		_lamp_time = 0.0
		_window_tween.tween_callback(set_process.bind(true))


## Inside the tunnel: periodic orange "passing lamp" flashes on the windows (sells the train speed).
func _process(delta: float) -> void:
	_lamp_time += delta
	var phase := fmod(_lamp_time, tunnel_lamp_interval) / tunnel_lamp_interval
	var intensity := pow(1.0 - phase, 6.0)
	_mat_window.albedo_color = window_tunnel_color.lerp(tunnel_lamp_color, intensity * 0.7)
