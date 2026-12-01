class_name LevelBuilder
extends Node3D
## Builds a train car from a LevelDB definition: shell, windows with a moving view, seats,
## KayKit props, sliding doors, the scrolling outside world and AI cover points.
##
## Performance notes (mobile):
## - One StaticBody3D holds every collision box.
## - Repeated geometry (seat parts, window frames, outside poles) uses shared meshes / MultiMesh.
## - No CSG at runtime.

const BULLET_HEIGHT := 1.0
const WALL_HEIGHT := 2.6
const WALL_T := 0.2
const NEAR_SILL := 0.9
const OUTSIDE_SPEED := 16.0

var level: Dictionary = {}
var car_length: float = 40.0
var car_width: float = 5.0
var half_w: float = 2.5
var half_l: float = 20.0
var theme: Dictionary = {}

var _body: StaticBody3D
var _blockers: Array[AABB] = []
var _mesh_cache: Dictionary = {}
var _mat_cache: Dictionary = {}
var _window_mat: ShaderMaterial
var _ground_mat: ShaderMaterial
var _strip_mat: StandardMaterial3D
var _poles: Array[Node3D] = []
var _lamps: Array[Node3D] = []
var _darkness: float = 0.0
var _headless: bool = false


func build(def: Dictionary) -> void:
	level = def
	car_length = def.get("length", 40.0)
	half_l = car_length * 0.5
	half_w = car_width * 0.5
	theme = def.get("theme", {})
	_headless = GameState.is_dedicated_server

	_body = StaticBody3D.new()
	_body.name = "CarBody"
	_body.collision_layer = 1
	_body.collision_mask = 0
	add_child(_body)

	_build_shell()
	if def.get("seats", false):
		_build_seats()
	for p in def.get("props", []):
		_add_prop(p[0], float(p[1]), float(p[2]), float(p[3]))
	_build_partitions(def.get("partitions", []))
	_build_windows()
	_build_outside()
	_generate_cover_points()


# ================================================================ materials / meshes

func _mat(key: String, color: Color, rough: float = 0.85, metallic: float = 0.0) -> StandardMaterial3D:
	if not _mat_cache.has(key):
		var m := StandardMaterial3D.new()
		m.albedo_color = color
		m.roughness = rough
		m.metallic = metallic
		_mat_cache[key] = m
	return _mat_cache[key]


func _box_mesh(size: Vector3) -> BoxMesh:
	if not _mesh_cache.has(size):
		var m := BoxMesh.new()
		m.size = size
		_mesh_cache[size] = m
	return _mesh_cache[size]


func _add_box(size: Vector3, pos: Vector3, mat: Material, collide: bool = true, show: bool = true,
		cast_shadow: bool = true, parent: Node3D = null) -> MeshInstance3D:
	var mi: MeshInstance3D = null
	if show and not _headless:
		mi = MeshInstance3D.new()
		mi.mesh = _box_mesh(size)
		mi.material_override = mat
		mi.position = pos
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if cast_shadow \
				else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		(parent if parent else _body).add_child(mi)
	if collide:
		_add_collision(size, Transform3D(Basis.IDENTITY, pos))
	return mi


func _add_collision(size: Vector3, xform: Transform3D) -> void:
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	cs.shape = shape
	cs.transform = xform
	_body.add_child(cs)
	# Axis-aligned bounds for cover generation (rotation approximated by swapping extents).
	var ext := (xform.basis * size).abs()
	_blockers.append(AABB(xform.origin - ext * 0.5, ext))


# ================================================================ shell

func _build_shell() -> void:
	var floor_col: Color = theme.get("floor", Color(0.2, 0.2, 0.22))
	var low_col: Color = theme.get("wall_low", Color(0.3, 0.3, 0.35))
	var high_col: Color = theme.get("wall_high", Color(0.8, 0.8, 0.8))
	var accent: Color = theme.get("accent", Color(0.9, 0.6, 0.2))

	var floor_mat := _mat("floor", floor_col, 0.95)
	if not _headless:
		var noise := FastNoiseLite.new()
		noise.frequency = 0.08
		var tex := NoiseTexture2D.new()
		tex.width = 128
		tex.height = 128
		tex.seamless = true
		tex.noise = noise
		floor_mat.albedo_texture = tex
		floor_mat.uv1_triplanar = true
		floor_mat.uv1_scale = Vector3(0.5, 0.5, 0.5)
	_add_box(Vector3(car_width, 0.2, car_length), Vector3(0, -0.1, 0), floor_mat, true, true, false)
	_add_box(Vector3(car_width + 0.6, 0.6, car_length + 0.4), Vector3(0, -0.5, 0), _mat("under", Color(0.08, 0.08, 0.09)), false, true, false)
	# Aisle runner with accent edges.
	var aisle_w := 1.3
	_add_box(Vector3(aisle_w, 0.012, car_length - 0.6), Vector3(0, 0.006, 0), _mat("aisle", floor_col.lightened(0.12).lerp(accent, 0.12)), false, true, false)
	for s in [-1.0, 1.0]:
		_add_box(Vector3(0.05, 0.014, car_length - 0.6), Vector3(s * aisle_w * 0.5, 0.008, 0), _mat("accent", accent, 0.4), false, true, false)

	# Far wall (-X): lower panel, upper panel, accent band, top cap and a light strip.
	var fx := -half_w - WALL_T * 0.5
	_add_collision(Vector3(WALL_T, WALL_HEIGHT, car_length), Transform3D(Basis.IDENTITY, Vector3(fx, WALL_HEIGHT * 0.5, 0)))
	_add_box(Vector3(WALL_T, 1.0, car_length), Vector3(fx, 0.5, 0), _mat("wall_low", low_col), false)
	_add_box(Vector3(WALL_T, WALL_HEIGHT - 1.0, car_length), Vector3(fx, 1.0 + (WALL_HEIGHT - 1.0) * 0.5, 0), _mat("wall_high", high_col), false)
	_add_box(Vector3(WALL_T + 0.04, 0.08, car_length), Vector3(fx, 1.0, 0), _mat("accent", accent, 0.4), false)
	_add_box(Vector3(WALL_T + 0.1, 0.12, car_length + 0.4), Vector3(fx, WALL_HEIGHT, 0), _mat("cap", low_col.darkened(0.3)), false)
	_strip_mat = StandardMaterial3D.new()
	_strip_mat.albedo_color = Color(1, 0.97, 0.9)
	_strip_mat.emission_enabled = true
	_strip_mat.emission = Color(1, 0.95, 0.85)
	_strip_mat.emission_energy_multiplier = 1.4
	_add_box(Vector3(0.06, 0.06, car_length - 1.0), Vector3(-half_w + 0.04, WALL_HEIGHT - 0.12, 0), _strip_mat, false, true, false)

	# Near wall (+X): full-height collision, low visible sill so the camera sees inside.
	var nx := half_w + WALL_T * 0.5
	_add_collision(Vector3(WALL_T, WALL_HEIGHT, car_length), Transform3D(Basis.IDENTITY, Vector3(nx, WALL_HEIGHT * 0.5, 0)))
	_add_box(Vector3(WALL_T, NEAR_SILL, car_length), Vector3(nx, NEAR_SILL * 0.5, 0), _mat("wall_low", low_col), false)
	_add_box(Vector3(WALL_T + 0.06, 0.08, car_length + 0.4), Vector3(nx, NEAR_SILL, 0), _mat("accent", accent, 0.4), false)

	# End walls with gangway doors and exit signs.
	var sign_mat := StandardMaterial3D.new()
	sign_mat.albedo_color = Color(0.2, 1.0, 0.45)
	sign_mat.emission_enabled = true
	sign_mat.emission = Color(0.2, 1.0, 0.45)
	sign_mat.emission_energy_multiplier = 2.0
	for side in [-1.0, 1.0]:
		var z: float = side * (half_l + WALL_T * 0.5)
		_add_box(Vector3(car_width + WALL_T * 2.0, WALL_HEIGHT, WALL_T), Vector3(0, WALL_HEIGHT * 0.5, z), _mat("wall_high", high_col))
		_add_box(Vector3(1.3, 2.2, 0.06), Vector3(0, 1.1, z - side * 0.13), _mat("door", low_col.darkened(0.25), 0.5, 0.3), false)
		_add_box(Vector3(0.36, 0.5, 0.07), Vector3(0, 1.5, z - side * 0.17), _mat("door_glass", Color(0.1, 0.12, 0.15), 0.1), false)
		_add_box(Vector3(0.5, 0.16, 0.05), Vector3(0, 2.38, z - side * 0.15), sign_mat, false, true, false)


func _build_seats() -> void:
	var c1: Color = theme.get("seat", Color(0.15, 0.3, 0.5))
	var c2: Color = theme.get("seat2", c1.lightened(0.2))
	var side_w := (car_width - 1.6) * 0.5
	var seat_x := 0.8 + side_w * 0.5
	var spacing := 3.2
	var backs: Array[Transform3D] = []
	var cushions: Array[Transform3D] = []
	var heads: Array[Transform3D] = []
	var arms: Array[Transform3D] = []
	var z := -half_l + 2.5
	while z <= half_l - 2.5:
		if not _near_partition(z):
			for side in [-1.0, 1.0]:
				var x: float = side * seat_x
				var back_pos := Vector3(x, 0.6, z)
				var cushion_pos := Vector3(x, 0.24, z + 0.45)
				backs.append(Transform3D(Basis.IDENTITY, back_pos))
				cushions.append(Transform3D(Basis.IDENTITY, cushion_pos))
				heads.append(Transform3D(Basis.IDENTITY, Vector3(x, 1.12, z + 0.04)))
				arms.append(Transform3D(Basis.IDENTITY, Vector3(side * 0.86, 0.55, z + 0.4)))
				_add_collision(Vector3(side_w, 1.2, 0.26), Transform3D(Basis.IDENTITY, back_pos))
				_add_collision(Vector3(side_w, 0.48, 0.62), Transform3D(Basis.IDENTITY, cushion_pos))
		z += spacing
	_multimesh("SeatBacks", _box_mesh(Vector3(side_w, 1.2, 0.26)), _mat("seat", c1), backs)
	_multimesh("SeatCushions", _box_mesh(Vector3(side_w, 0.48, 0.62)), _mat("seat2", c2), cushions)
	_multimesh("SeatHeads", _box_mesh(Vector3(side_w * 0.92, 0.2, 0.34)), _mat("seat2", c2), heads)
	_multimesh("SeatArms", _box_mesh(Vector3(0.07, 0.07, 0.6)), _mat("metal", Color(0.75, 0.76, 0.8), 0.3, 0.8), arms)
	# Grab poles and luggage racks (visual only).
	var poles: Array[Transform3D] = []
	z = -half_l + 4.1
	while z <= half_l - 4.0:
		if not _near_partition(z):
			poles.append(Transform3D(Basis.IDENTITY, Vector3(0.62, 1.25, z)))
			poles.append(Transform3D(Basis.IDENTITY, Vector3(-0.62, 1.25, z)))
		z += 6.4
	var pole_mesh := CylinderMesh.new()
	pole_mesh.top_radius = 0.03
	pole_mesh.bottom_radius = 0.03
	pole_mesh.height = 2.5
	pole_mesh.radial_segments = 8
	_multimesh("GrabPoles", pole_mesh, _mat("metal", Color(0.75, 0.76, 0.8), 0.3, 0.8), poles)
	_add_box(Vector3(0.55, 0.04, car_length - 3.0), Vector3(-half_w + 0.3, 2.05, 0), _mat("metal", Color(0.75, 0.76, 0.8), 0.3, 0.8), false, true, false)


func _multimesh(node_name: String, mesh: Mesh, mat: Material, xforms: Array[Transform3D]) -> void:
	if _headless or xforms.is_empty():
		return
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


func _near_partition(z: float) -> bool:
	for pz in level.get("partitions", []):
		if absf(z - float(pz)) < 2.0:
			return true
	return false


func _build_partitions(list: Array) -> void:
	var door_w := 1.4
	var seg_w := (car_width - door_w) * 0.5
	var low_col: Color = theme.get("wall_low", Color(0.3, 0.3, 0.35))
	var high_col: Color = theme.get("wall_high", Color(0.8, 0.8, 0.8))
	for pz_v in list:
		var pz := float(pz_v)
		for side in [-1.0, 1.0]:
			var x: float = side * (door_w * 0.5 + seg_w * 0.5)
			_add_collision(Vector3(seg_w, WALL_HEIGHT, 0.2), Transform3D(Basis.IDENTITY, Vector3(x, WALL_HEIGHT * 0.5, pz)))
			# Near-side segment drawn low so it never hides characters from the camera.
			var vis_h := WALL_HEIGHT if side < 0.0 else NEAR_SILL + 0.4
			_add_box(Vector3(seg_w, minf(vis_h, 1.0), 0.2), Vector3(x, minf(vis_h, 1.0) * 0.5, pz), _mat("wall_low", low_col), false)
			if vis_h > 1.0:
				_add_box(Vector3(seg_w, vis_h - 1.0, 0.2), Vector3(x, 1.0 + (vis_h - 1.0) * 0.5, pz), _mat("wall_high", high_col), false)
		var door := SlidingDoor.new()
		door.name = "SlidingDoor_%d" % int(pz)
		door.door_width = door_w
		door.door_height = 2.2
		door.door_material = _mat("door", low_col.darkened(0.25), 0.5, 0.3)
		door.position = Vector3(0, 0, pz)
		add_child(door)


func _build_windows() -> void:
	if _headless:
		return
	_window_mat = ShaderMaterial.new()
	_window_mat.shader = load("res://shaders/window_view.gdshader")
	var quad := QuadMesh.new()
	quad.size = Vector2(2.1, 0.9)
	var frame_mat := _mat("frame", theme.get("wall_low", Color(0.3, 0.3, 0.35)).darkened(0.35), 0.4, 0.4)
	var z := -half_l + 2.4
	while z <= half_l - 2.4:
		if not _near_partition(z):
			var mi := MeshInstance3D.new()
			mi.mesh = quad
			mi.material_override = _window_mat
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mi.position = Vector3(-half_w + 0.012, 1.68, z)
			mi.rotation.y = PI * 0.5
			add_child(mi)
			for dy in [-0.49, 0.49]:
				_add_box(Vector3(0.05, 0.08, 2.26), Vector3(-half_w + 0.03, 1.68 + dy, z), frame_mat, false, true, false)
			for dz in [-1.09, 1.09]:
				_add_box(Vector3(0.05, 1.06, 0.08), Vector3(-half_w + 0.03, 1.68, z + dz), frame_mat, false, true, false)
		z += 3.2


func _build_outside() -> void:
	if _headless:
		return
	_ground_mat = ShaderMaterial.new()
	_ground_mat.shader = load("res://shaders/track_ground.gdshader")
	var plane := PlaneMesh.new()
	plane.size = Vector2(90, car_length + 80)
	var ground := MeshInstance3D.new()
	ground.mesh = plane
	ground.material_override = _ground_mat
	ground.position = Vector3(0, -0.85, 0)
	ground.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(ground)
	# Catenary poles (daylight) and tunnel lamps (tunnel) streaming past on the near side.
	var pole_mat := _mat("pole", Color(0.25, 0.26, 0.28), 0.6, 0.5)
	var lamp_mat := StandardMaterial3D.new()
	lamp_mat.albedo_color = Color(1, 0.6, 0.25)
	lamp_mat.emission_enabled = true
	lamp_mat.emission = Color(1, 0.6, 0.25)
	lamp_mat.emission_energy_multiplier = 3.0
	for i in 8:
		var pole := Node3D.new()
		# Far side only: anything on the near (+X) side would sit between the camera and the car.
		pole.position = Vector3(-4.6, 0, -half_l - 20.0 + i * 12.0)
		add_child(pole)
		_add_box(Vector3(0.18, 4.6, 0.18), Vector3(0, 1.4, 0), pole_mat, false, true, false, pole)
		_add_box(Vector3(2.6, 0.1, 0.1), Vector3(1.2, 3.6, 0), pole_mat, false, true, false, pole)
		_poles.append(pole)
		var lamp := Node3D.new()
		lamp.position = Vector3(-4.0, 0, -half_l - 20.0 + i * 9.0)
		lamp.visible = false
		add_child(lamp)
		_add_box(Vector3(0.14, 0.14, 0.9), Vector3(0, 3.3, 0), lamp_mat, false, true, false, lamp)
		_lamps.append(lamp)


func _process(delta: float) -> void:
	if _poles.is_empty():
		return
	var span_min := -half_l - 24.0
	var span := car_length + 48.0
	for p in _poles:
		p.position.z += OUTSIDE_SPEED * delta
		if p.position.z > span_min + span:
			p.position.z -= span
	for l in _lamps:
		l.position.z += OUTSIDE_SPEED * 1.6 * delta
		if l.position.z > span_min + span:
			l.position.z -= span


## 0 = daylight, 1 = pitch-black tunnel. Driven by the TunnelCycleManager.
func set_darkness(d: float) -> void:
	_darkness = d
	if _window_mat:
		_window_mat.set_shader_parameter("darkness", d)
	if _ground_mat:
		_ground_mat.set_shader_parameter("darkness", d)
	if _strip_mat:
		_strip_mat.emission_energy_multiplier = lerpf(1.4, 0.0, d)
		_strip_mat.albedo_color = Color(1, 0.97, 0.9).lerp(Color(0.05, 0.05, 0.06), d)
	var tunnel := d > 0.5
	for p in _poles:
		p.visible = not tunnel
	for l in _lamps:
		l.visible = tunnel


# ================================================================ props

func _add_prop(key: String, x: float, z: float, yaw_deg: float) -> void:
	if not LevelDB.PROPS.has(key):
		push_warning("Unknown prop: " + key)
		return
	var def: Dictionary = LevelDB.PROPS[key]
	var holder := Node3D.new()
	holder.position = Vector3(x, 0, z)
	holder.rotation.y = deg_to_rad(yaw_deg)
	add_child(holder)
	var inst := CharacterVisual.get_scene(def["path"]).instantiate() as Node3D
	inst.scale = Vector3.ONE * float(def["scale"])
	holder.add_child(inst)
	var bounds := _model_aabb(inst)
	inst.position = Vector3(-bounds.get_center().x, -bounds.position.y, -bounds.get_center().z)
	if not def.get("shadow", true):
		for m in inst.find_children("*", "GeometryInstance3D", true, false):
			(m as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if _headless:
		inst.visible = false
	if not def.get("collide", true):
		return
	var size := bounds.size
	if def.has("col_h"):
		size.y = float(def["col_h"])
	var shrink: float = def.get("col_shrink", 1.0)
	size.x *= shrink
	size.z *= shrink
	_add_collision(size, Transform3D(Basis(Vector3.UP, deg_to_rad(yaw_deg)), Vector3(x, size.y * 0.5, z)))


func _model_aabb(root: Node3D) -> AABB:
	var out := AABB()
	var first := true
	var stack: Array = [[root, root.transform]]
	while not stack.is_empty():
		var item: Array = stack.pop_back()
		var node: Node = item[0]
		var xf: Transform3D = item[1]
		if node is MeshInstance3D and (node as MeshInstance3D).mesh:
			var a: AABB = xf * (node as MeshInstance3D).mesh.get_aabb()
			out = a if first else out.merge(a)
			first = false
		for c in node.get_children():
			if c is Node3D:
				stack.append([c, xf * (c as Node3D).transform])
	return out


# ================================================================ AI cover points

## Every collision box taller than the bullet line is full cover. Candidate points are placed on all
## four sides of it and kept if they are inside the car and not inside another blocker.
func _generate_cover_points() -> void:
	var root := Node3D.new()
	root.name = "CoverPoints"
	add_child(root)
	var count := 0
	for b in _blockers:
		if b.size.y < BULLET_HEIGHT + 0.05 or b.size.y > WALL_HEIGHT - 0.1:
			continue  # too low to block bullets, or a wall
		if b.size.x > car_width * 0.9 or b.size.z > car_length * 0.5:
			continue
		var c := b.get_center()
		var candidates := [
			Vector3(c.x, 0, b.position.z - 0.5), Vector3(c.x, 0, b.end.z + 0.5),
			Vector3(b.position.x - 0.5, 0, c.z), Vector3(b.end.x + 0.5, 0, c.z),
		]
		for p: Vector3 in candidates:
			if absf(p.x) > half_w - 0.4 or absf(p.z) > half_l - 0.6:
				continue
			if _inside_any_blocker(p, 0.3):
				continue
			var m := Marker3D.new()
			m.position = p
			m.add_to_group("cover_point")
			root.add_child(m)
			count += 1


func _inside_any_blocker(p: Vector3, margin: float) -> bool:
	for b in _blockers:
		if b.size.y < 0.3:
			continue
		if p.x > b.position.x - margin and p.x < b.end.x + margin and p.z > b.position.z - margin and p.z < b.end.z + margin:
			return true
	return false


## True if a point (y ignored) is free of geometry: used for spawn validation.
func is_point_free(p: Vector3, margin: float = 0.4) -> bool:
	return absf(p.x) < half_w - margin and absf(p.z) < half_l - margin and not _inside_any_blocker(p, margin)
