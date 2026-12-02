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
	theme = def.get("theme", {})
	_headless = GameState.is_dedicated_server
	var kind: String = def.get("kind", "train")
	if kind != "train":
		var size: Array = def.get("size", [12.0, 30.0])
		car_width = float(size[0])
		car_length = float(size[1])
	half_l = car_length * 0.5
	half_w = car_width * 0.5

	_body = StaticBody3D.new()
	_body.name = "CarBody"
	_body.collision_layer = 1
	_body.collision_mask = 0
	add_child(_body)

	add_to_group("level_builder")
	if kind != "train":
		_build_open_scene(kind)
		_generate_cover_points()
		_build_nav()
		return

	_build_shell()
	if def.get("seats", false):
		_build_seats()
	for p in def.get("props", []):
		_add_prop(p[0], float(p[1]), float(p[2]), float(p[3]))
	_build_partitions(def.get("partitions", []))
	_build_windows()
	_build_outside()
	_generate_cover_points()
	_build_nav()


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
	# Open scenes: "power" cycle = lights go out; "night" cycle = streetlights get brighter.
	var night := String(level.get("cycle", "tunnel")) == "night"
	for g in _glows:
		var m: StandardMaterial3D = g[0]
		var k := (0.35 + 0.65 * d) if (night and g[2]) else (1.0 - d * 0.97)
		m.emission_energy_multiplier = float(g[1]) * k
	for l in _dyn_lights:
		var light: Light3D = l[0]
		var k2 := (0.25 + 0.75 * d) if night else (1.0 - d)
		light.light_energy = float(l[1]) * k2
		light.visible = light.light_energy > 0.02
	for s in _signs:
		(s as Label3D).modulate.a = 1.0 if night else (1.0 - 0.85 * d)


# ================================================================ props

func _add_prop(key: String, x: float, z: float, yaw_deg: float, y: float = 0.0) -> void:
	if not LevelDB.PROPS.has(key):
		push_warning("Unknown prop: " + key)
		return
	var def: Dictionary = LevelDB.PROPS[key]
	var holder := Node3D.new()
	holder.position = Vector3(x, y, z)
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
		if b.size.y < BULLET_HEIGHT + 0.05 or b.size.y > 2.75:
			continue  # too low to block bullets, or an outer wall
		if maxf(b.size.x, b.size.z) > minf(9.0, car_length * 0.5) or b.size.x > car_width * 0.9:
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


# ================================================================ open scenes
# Store, night market, metro station, apartment, school, park, downtown street.
# Interior walls use a "cutaway" look: full-height collision (they block bullets and sight)
# but are drawn only 1.5 m tall so the fixed camera can always see inside every room.

const CUTAWAY_H := 1.5
const OPEN_WALL_H := 2.6
const STALL_COLORS: Array[Color] = [Color(0.85, 0.2, 0.18), Color(0.95, 0.55, 0.12), Color(0.95, 0.8, 0.2),
	Color(0.15, 0.65, 0.6), Color(0.2, 0.45, 0.85), Color(0.6, 0.3, 0.75), Color(0.9, 0.35, 0.55), Color(0.3, 0.65, 0.25)]
const STALL_WORDS: PackedStringArray = ["BUBBLE TEA", "STINKY TOFU", "OYSTER OMELET", "FRIED CHICKEN",
	"GRILLED SQUID", "PORK BUNS", "TAIYAKI", "BEEF NOODLES", "SHAVED ICE", "SAUSAGES", "SCALLION PANCAKE", "TEMPURA"]
const STALL_FOOD: PackedStringArray = ["food_burger", "food_dinner", "pot_stew", "food_stew", "plate", "jar", "ketchup"]

var _glows: Array = []        # [StandardMaterial3D, base_energy, brighter_at_night]
var _dyn_lights: Array = []   # [Light3D, base_energy]
var _signs: Array = []
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _sphere_cache: Dictionary = {}


func _glow_mat(color: Color, energy: float, night_light: bool = false) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.emission_enabled = true
	m.emission = color
	m.emission_energy_multiplier = energy
	_glows.append([m, energy, night_light])
	return m


func _sphere(radius: float, height: float = -1.0) -> SphereMesh:
	var key := Vector2(radius, height)
	if not _sphere_cache.has(key):
		var s := SphereMesh.new()
		s.radius = radius
		s.height = radius * 2.0 if height < 0.0 else height
		s.radial_segments = 10
		s.rings = 6
		_sphere_cache[key] = s
	return _sphere_cache[key]


## Box part of a (possibly rotated) feature: visual under `holder`, collision in world space.
func _part(holder: Node3D, size: Vector3, local_pos: Vector3, mat: Material, collide: bool = true,
		show: bool = true, cast_shadow: bool = true) -> void:
	if show:
		_add_box(size, local_pos, mat, false, true, cast_shadow, holder)
	if collide:
		_add_collision(size, holder.transform * Transform3D(Basis.IDENTITY, local_pos))


func _holder(x: float, z: float, yaw_deg: float, y: float = 0.0) -> Node3D:
	var h := Node3D.new()
	h.position = Vector3(x, y, z)
	h.rotation.y = deg_to_rad(yaw_deg)
	add_child(h)
	return h


func _mesh_at(holder: Node3D, mesh: Mesh, local_pos: Vector3, mat: Material, cast_shadow: bool = false) -> void:
	if _headless:
		return
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = local_pos
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if cast_shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	holder.add_child(mi)


func _build_open_scene(kind: String) -> void:
	_rng.seed = hash(String(level.get("id", "scene")))
	var floor_def: Array = level.get("floor", [Color(0.5, 0.5, 0.5), "concrete"])
	_build_floor(floor_def[0], String(floor_def[1]), kind == "outdoor")
	if kind == "indoor":
		_build_indoor_perimeter()
	else:
		_build_outdoor_perimeter()
	for w in level.get("walls", []):
		_add_interior_wall(float(w[0]), float(w[1]), float(w[2]), float(w[3]))
	for f in level.get("features", []):
		_add_feature(f)
	for p in level.get("props", []):
		_add_prop(p[0], float(p[1]), float(p[2]), float(p[3]))


# ---------------------------------------------------------------- floor & perimeter

func _pattern_texture(style: String, c: Color) -> ImageTexture:
	var img := Image.create(64, 64, false, Image.FORMAT_RGB8)
	for y in 64:
		for x in 64:
			var n := _rng.randf()
			var col := c
			match style:
				"tile":
					col = c.darkened(0.05) if (x / 32 + y / 32) % 2 == 0 else c
					if x % 32 == 0 or y % 32 == 0:
						col = c.darkened(0.3)
				"wood":
					var plank: int = y / 16
					col = c.darkened(0.04 * float((plank * 37) % 5))
					if y % 16 == 0 or (x + plank * 23) % 64 == 0:
						col = c.darkened(0.4)
					col = col.darkened(0.06 * n)
				"asphalt":
					col = c.lightened(0.18 * n) if n > 0.88 else c.darkened(0.12 * n)
				"grass":
					col = c.darkened(0.25 * n) if n < 0.5 else c.lightened(0.15 * (n - 0.5))
				_:
					col = c.darkened(0.08 * n)
					if x % 64 == 0 or y % 64 == 0:
						col = c.darkened(0.22)
			img.set_pixel(x, y, col)
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


func _textured_mat(style: String, color: Color, uv: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.roughness = 0.9
	if _headless:
		m.albedo_color = color
		return m
	m.albedo_texture = _pattern_texture(style, color)
	m.uv1_triplanar = true
	m.uv1_scale = Vector3.ONE * uv
	return m


func _build_floor(color: Color, style: String, outdoor: bool) -> void:
	var uv := 0.85 if style == "tile" else (0.6 if style == "wood" else 0.3)
	var m := _textured_mat(style, color, uv)
	_add_box(Vector3(car_width, 0.2, car_length), Vector3(0, -0.1, 0), m, true, true, false)
	var surround_col: Color = level.get("surround", color.darkened(0.35))
	var sm := _textured_mat("asphalt" if outdoor else "concrete", surround_col, 0.25)
	_add_box(Vector3(car_width + 40.0, 0.2, car_length + 40.0), Vector3(0, -0.13, 0), sm, false, true, false)


func _build_indoor_perimeter() -> void:
	var low: Color = theme.get("wall_low", Color(0.4, 0.4, 0.45))
	var high: Color = theme.get("wall_high", Color(0.85, 0.85, 0.82))
	var accent: Color = theme.get("accent", Color(0.9, 0.6, 0.2))
	var h := 2.8
	var fx := -half_w - WALL_T * 0.5
	var nx := half_w + WALL_T * 0.5
	_add_collision(Vector3(WALL_T, 3.0, car_length), Transform3D(Basis.IDENTITY, Vector3(fx, 1.5, 0)))
	_add_box(Vector3(WALL_T, 1.0, car_length), Vector3(fx, 0.5, 0), _mat("wall_low", low), false)
	_add_box(Vector3(WALL_T, h - 1.0, car_length), Vector3(fx, 1.0 + (h - 1.0) * 0.5, 0), _mat("wall_high", high), false)
	_add_box(Vector3(WALL_T + 0.04, 0.08, car_length), Vector3(fx, 1.0, 0), _mat("accent", accent, 0.4), false)
	_add_collision(Vector3(WALL_T, 3.0, car_length), Transform3D(Basis.IDENTITY, Vector3(nx, 1.5, 0)))
	_add_box(Vector3(WALL_T, NEAR_SILL, car_length), Vector3(nx, NEAR_SILL * 0.5, 0), _mat("wall_low", low), false)
	_add_box(Vector3(WALL_T + 0.06, 0.08, car_length + 0.4), Vector3(nx, NEAR_SILL, 0), _mat("accent", accent, 0.4), false)
	for side in [-1.0, 1.0]:
		var z: float = side * (half_l + WALL_T * 0.5)
		_add_collision(Vector3(car_width + WALL_T * 2.0, 3.0, WALL_T), Transform3D(Basis.IDENTITY, Vector3(0, 1.5, z)))
		_add_box(Vector3(car_width + WALL_T * 2.0, h, WALL_T), Vector3(0, h * 0.5, z), _mat("wall_high", high), false)
		_add_box(Vector3(car_width + WALL_T * 2.0, 1.0, WALL_T + 0.02), Vector3(0, 0.5, z), _mat("wall_low", low), false)
	# Ceiling light strips (they go dark in a power cut).
	# Light strip along the top of the far wall (goes dark in a power cut). Nothing hangs between
	# the camera and the rooms.
	var light_mat := _glow_mat(Color(0.95, 0.97, 1.0), 1.4)
	_add_box(Vector3(0.08, 0.08, car_length - 1.0), Vector3(-half_w + 0.06, h - 0.15, 0), light_mat, false, true, false)


func _build_outdoor_perimeter() -> void:
	var curb := _mat("curb", Color(0.55, 0.55, 0.52))
	for side in [-1.0, 1.0]:
		_add_collision(Vector3(0.4, 3.0, car_length), Transform3D(Basis.IDENTITY, Vector3(side * (half_w + 0.2), 1.5, 0)))
		_add_collision(Vector3(car_width, 3.0, 0.4), Transform3D(Basis.IDENTITY, Vector3(0, 1.5, side * (half_l + 0.2))))
		_add_box(Vector3(0.25, 0.18, car_length), Vector3(side * (half_w + 0.12), 0.09, 0), curb, false, true, false)
		# Striped barrier at both ends.
		var bar := _holder(0, side * (half_l + 0.1), 0)
		for i in int(car_width / 1.2):
			var bx := -half_w + 0.6 + i * 1.2
			var bc := Color(0.95, 0.95, 0.95) if i % 2 == 0 else Color(0.9, 0.2, 0.15)
			_part(bar, Vector3(1.1, 0.9, 0.12), Vector3(bx, 0.6, 0), _mat("barrier_" + str(i % 2), bc), false)


func _add_interior_wall(x: float, z: float, sx: float, sz: float) -> void:
	var low: Color = theme.get("wall_low", Color(0.4, 0.4, 0.45))
	var high: Color = theme.get("wall_high", Color(0.85, 0.85, 0.82))
	var accent: Color = theme.get("accent", Color(0.9, 0.6, 0.2))
	_add_collision(Vector3(sx, OPEN_WALL_H, sz), Transform3D(Basis.IDENTITY, Vector3(x, OPEN_WALL_H * 0.5, z)))
	_add_box(Vector3(sx, CUTAWAY_H, sz), Vector3(x, CUTAWAY_H * 0.5, z), _mat("wall_high", high), false)
	_add_box(Vector3(sx + 0.02, 0.3, sz + 0.02), Vector3(x, 0.15, z), _mat("wall_low", low), false)
	_add_box(Vector3(sx + 0.04, 0.06, sz + 0.04), Vector3(x, CUTAWAY_H, z), _mat("accent", accent, 0.4), false, true, false)


# ---------------------------------------------------------------- feature dispatcher

func _add_feature(f: Array) -> void:
	var k := String(f[0])
	match k:
		"stall":
			_stall(float(f[1]), float(f[2]), float(f[3]), int(f[4]))
		"string_lights":
			_string_lights(Vector3(float(f[1]), float(f[5]), float(f[2])), Vector3(float(f[3]), float(f[5]), float(f[4])))
		"lantern":
			_lantern(float(f[1]), float(f[2]), float(f[3]))
		"shelves":
			_shelves(float(f[1]), float(f[2]), float(f[3]), float(f[4]))
		"fridges":
			_fridges(float(f[1]), float(f[2]), float(f[3]), float(f[4]))
		"checkout":
			_checkout(float(f[1]), float(f[2]), float(f[3]))
		"pillar":
			_pillar(float(f[1]), float(f[2]))
		"train":
			_parked_train(float(f[1]), float(f[2]), float(f[3]))
		"gates":
			_gates(float(f[1]), float(f[2]), float(f[3]))
		"tree":
			_tree(float(f[1]), float(f[2]), float(f[3]) if f.size() > 3 else 1.0)
		"hedge":
			_hedge(float(f[1]), float(f[2]), float(f[3]), float(f[4]))
		"fountain":
			_fountain(float(f[1]), float(f[2]), float(f[3]))
		"streetlight":
			_streetlight(float(f[1]), float(f[2]), float(f[3]), f.size() > 4 and bool(f[4]))
		"strip":
			_strip(float(f[1]), float(f[2]), float(f[3]), float(f[4]), float(f[5]), f[6])
		"lane_dashes":
			_lane_dashes(float(f[1]), float(f[2]), float(f[3]))
		"crosswalk":
			_crosswalk(float(f[1]), float(f[2]), float(f[3]))
		"desks":
			_desks(float(f[1]), float(f[2]), int(f[3]), int(f[4]), float(f[5]), float(f[6]), float(f[7]))
		"lockers":
			_lockers(float(f[1]), float(f[2]), float(f[3]), float(f[4]), f[5] if f.size() > 5 else Color(0.25, 0.45, 0.75))
		"board":
			_board(float(f[1]), float(f[2]), float(f[3]), float(f[4]))
		"sign":
			_sign(float(f[1]), float(f[2]), float(f[3]), float(f[4]), String(f[5]), f[6])
		"building":
			_add_prop(String(f[4]), float(f[1]), float(f[2]), float(f[3]))
		"exit_gate":
			_exit_gate(float(f[1]), float(f[2]), float(f[3]))
		"escalator":
			_escalator(float(f[1]), float(f[2]), float(f[3]))
		"prop":
			_add_prop(String(f[1]), float(f[2]), float(f[3]), float(f[4]), float(f[5]) if f.size() > 5 else 0.0)
		_:
			push_warning("Unknown feature: " + k)


# ---------------------------------------------------------------- night market

## Food stall. Local frame: the counter faces +Z (the street), the canopy covers the vendor side.
func _stall(x: float, z: float, yaw: float, variant: int) -> void:
	var h := _holder(x, z, yaw)
	var col := STALL_COLORS[variant % STALL_COLORS.size()]
	var wood := _mat("stall_wood", Color(0.45, 0.3, 0.2))
	var metal := _mat("metal", Color(0.75, 0.76, 0.8), 0.3, 0.8)
	var cloth := _mat("stall_" + str(variant % 8), col)
	_part(h, Vector3(2.3, 1.1, 0.7), Vector3(0, 0.55, 0), wood)
	_part(h, Vector3(2.34, 0.08, 0.74), Vector3(0, 1.12, 0), cloth, false)
	_part(h, Vector3(2.3, 0.9, 0.6), Vector3(0, 0.45, -1.25), wood)
	# Stalls on the camera side (+X) skip the roof so they never hide the street.
	var near_side := x > 1.0
	var word := STALL_WORDS[(variant * 7 + int(absf(z) * 3.0)) % STALL_WORDS.size()]
	if near_side:
		_part(h, Vector3(2.3, 0.3, 0.05), Vector3(0, 1.35, 0.36), _glow_mat(col.lightened(0.2), 0.9), false, true, false)
		_label(h, Vector3(0, 1.9, 0.45), word, col.lightened(0.5), 54, true)
	else:
		for px in [-1.12, 1.12]:
			for pz in [0.32, -1.5]:
				_part(h, Vector3(0.07, 2.45, 0.07), Vector3(px, 1.22, pz), metal, false)
		_part(h, Vector3(2.7, 0.1, 2.3), Vector3(0, 2.48, -0.6), cloth, false)
		_part(h, Vector3(2.7, 0.32, 0.05), Vector3(0, 2.3, 0.55), _mat("stall_light_" + str(variant % 8), col.lightened(0.35)), false, true, false)
		_part(h, Vector3(1.9, 0.42, 0.06), Vector3(0, 2.85, 0.45), _glow_mat(col.lightened(0.2), 0.9), false, true, false)
		_mesh_at(h, _sphere(0.11), Vector3(0, 2.15, 0.1), _glow_mat(Color(1.0, 0.85, 0.55), 1.8))
		_label(h, Vector3(0, 3.35, 0.45), word, col.lightened(0.5), 54, true)
	for i in 2:
		var food: String = STALL_FOOD[(variant + i * 3 + int(absf(z))) % STALL_FOOD.size()]
		var p := h.transform * Vector3(-0.55 + i * 1.05, 0, 0.0)
		_add_prop(food, p.x, p.z, yaw + _rng.randf_range(-30, 30), 1.16)


func _string_lights(a: Vector3, b: Vector3) -> void:
	if _headless:
		return
	var colors := [Color(1.0, 0.85, 0.5), Color(1.0, 0.35, 0.3), Color(0.5, 0.8, 1.0)]
	var groups: Array = [[], [], []]
	var n := maxi(2, int(a.distance_to(b) / 0.7))
	for i in n + 1:
		var t := float(i) / float(n)
		var p := a.lerp(b, t)
		p.y -= 0.35 * sin(PI * t)
		(groups[i % 3] as Array).append(Transform3D(Basis.IDENTITY, p))
	for c in 3:
		var list: Array[Transform3D] = []
		for xf in groups[c]:
			list.append(xf)
		_multimesh("Bulbs", _sphere(0.06), _glow_mat(colors[c], 1.5), list)


func _lantern(x: float, z: float, y: float) -> void:
	var h := _holder(x, z, 0, y)
	_mesh_at(h, _sphere(0.26, 0.4), Vector3.ZERO, _glow_mat(Color(0.95, 0.15, 0.1), 0.9))
	var cap := CylinderMesh.new()
	cap.top_radius = 0.12
	cap.bottom_radius = 0.12
	cap.height = 0.06
	var gold := _mat("gold", Color(0.95, 0.75, 0.2), 0.3, 0.7)
	_mesh_at(h, cap, Vector3(0, 0.25, 0), gold)
	_mesh_at(h, cap, Vector3(0, -0.25, 0), gold)


# ---------------------------------------------------------------- store

## Double-sided gondola shelf, length along local X. Tall enough to stop bullets.
func _shelves(x: float, z: float, length: float, yaw: float) -> void:
	var h := _holder(x, z, yaw)
	var frame := _mat("shelf_frame", Color(0.82, 0.83, 0.85), 0.5, 0.3)
	_part(h, Vector3(length, 1.55, 0.8), Vector3(0, 0.775, 0), frame, true, false)
	_part(h, Vector3(length, 0.12, 0.85), Vector3(0, 0.06, 0), _mat("shelf_base", Color(0.3, 0.3, 0.33)), false)
	_part(h, Vector3(length, 1.55, 0.08), Vector3(0, 0.775, 0), frame, false)
	for lvl in 3:
		_part(h, Vector3(length, 0.04, 0.8), Vector3(0, 0.45 + lvl * 0.45, 0), frame, false, true, false)
	if _headless:
		return
	var palette := [Color(0.9, 0.3, 0.25), Color(0.95, 0.8, 0.25), Color(0.3, 0.6, 0.9), Color(0.35, 0.75, 0.4), Color(0.9, 0.55, 0.2)]
	var groups: Array = [[], [], [], [], []]
	var count := int(length / 0.26)
	for side in [-1.0, 1.0]:
		for lvl in 3:
			for i in count:
				if _rng.randf() < 0.12:
					continue
				var px := -length * 0.5 + 0.13 + i * 0.26
				var hgt := _rng.randf_range(0.18, 0.32)
				var local := Transform3D(Basis.IDENTITY.scaled(Vector3(0.2, hgt, 0.26)), Vector3(px, 0.47 + lvl * 0.45 + hgt * 0.5, side * 0.22))
				(groups[_rng.randi() % 5] as Array).append(h.transform * local)
	var unit := _box_mesh(Vector3.ONE)
	for g in 5:
		var list: Array[Transform3D] = []
		for xf in groups[g]:
			list.append(xf)
		_multimesh("Products", unit, _mat("product_" + str(g), palette[g], 0.6), list)


## Wall of glowing drink fridges, length along local X, glass facing local +Z.
func _fridges(x: float, z: float, length: float, yaw: float) -> void:
	var h := _holder(x, z, yaw)
	_part(h, Vector3(length, 2.1, 0.8), Vector3(0, 1.05, 0), _mat("fridge_body", Color(0.85, 0.87, 0.9), 0.4, 0.2))
	_part(h, Vector3(length - 0.1, 1.7, 0.02), Vector3(0, 1.0, 0.41), _glow_mat(Color(0.75, 0.9, 1.0), 0.9), false, true, false)
	var doors := int(length / 1.0)
	for i in doors + 1:
		var dx := -length * 0.5 + i * (length / float(doors))
		_part(h, Vector3(0.06, 1.75, 0.04), Vector3(dx, 1.0, 0.43), _mat("metal_dark", Color(0.3, 0.3, 0.33), 0.4, 0.6), false, true, false)


func _checkout(x: float, z: float, yaw: float) -> void:
	var h := _holder(x, z, yaw)
	_part(h, Vector3(2.2, 1.08, 0.7), Vector3(0, 0.54, 0), _mat("checkout", Color(0.25, 0.55, 0.35)))
	_part(h, Vector3(2.24, 0.06, 0.74), Vector3(0, 1.1, 0), _mat("counter_top", Color(0.9, 0.9, 0.88)), false)
	_part(h, Vector3(0.45, 0.25, 0.35), Vector3(-0.5, 1.25, 0), _mat("metal_dark", Color(0.3, 0.3, 0.33), 0.4, 0.6), false)
	_part(h, Vector3(0.35, 0.22, 0.03), Vector3(-0.5, 1.5, 0.1), _glow_mat(Color(0.4, 0.95, 0.6), 1.2), false, true, false)
	_part(h, Vector3(0.8, 0.7, 0.4), Vector3(0.6, 0.35, 0.55), _mat("product_1", Color(0.95, 0.8, 0.25), 0.6), false)


# ---------------------------------------------------------------- station

func _pillar(x: float, z: float) -> void:
	var high: Color = theme.get("wall_high", Color(0.85, 0.85, 0.82))
	_add_box(Vector3(0.8, 3.0, 0.8), Vector3(x, 1.5, z), _mat("pillar", high.darkened(0.08)))
	_add_box(Vector3(0.84, 0.1, 0.84), Vector3(x, 1.2, z), _mat("accent", theme.get("accent", Color(0.9, 0.6, 0.2)), 0.4), false, true, false)


## Parked metro train along Z: a long blocker with a lit window band facing the platform (+X).
func _parked_train(x: float, z: float, length: float) -> void:
	_add_box(Vector3(2.6, 2.9, length), Vector3(x, 1.45, z), _mat("train_body", Color(0.78, 0.8, 0.84), 0.35, 0.5))
	_add_box(Vector3(2.64, 0.2, length), Vector3(x, 0.9, z), _mat("accent", theme.get("accent", Color(0.9, 0.6, 0.2)), 0.4), false, true, false)
	_add_box(Vector3(0.02, 0.8, length - 1.0), Vector3(x + 1.31, 1.75, z), _glow_mat(Color(0.95, 0.95, 0.85), 1.3), false, true, false)
	var doors := int(length / 4.0)
	for i in doors:
		var dz := z - length * 0.5 + 2.0 + i * 4.0
		_add_box(Vector3(0.03, 2.1, 1.3), Vector3(x + 1.32, 1.05, dz), _mat("train_door", Color(0.55, 0.57, 0.62), 0.3, 0.6), false, true, false)


## Row of ticket gates between x0 and x1 at z (1 m gaps to walk through).
func _gates(x0: float, x1: float, z: float) -> void:
	var px := x0
	while px <= x1 + 0.01:
		_add_box(Vector3(0.28, 1.1, 1.0), Vector3(px, 0.55, z), _mat("gate", Color(0.35, 0.37, 0.42), 0.4, 0.5))
		_add_box(Vector3(0.24, 0.04, 0.3), Vector3(px, 1.12, z + 0.3), _glow_mat(Color(0.3, 1.0, 0.5), 2.0), false, true, false)
		px += 1.35


func _escalator(x: float, z: float, yaw: float) -> void:
	var h := _holder(x, z, yaw)
	for i in 6:
		_part(h, Vector3(1.4, 0.06, 0.33), Vector3(0, 0.03, -i * 0.35), _mat("step", Color(0.4, 0.42, 0.45), 0.4, 0.6), false, true, false)
	for sx in [-0.8, 0.8]:
		_part(h, Vector3(0.1, 1.0, 2.2), Vector3(sx, 0.5, -0.9), _mat("metal", Color(0.75, 0.76, 0.8), 0.3, 0.8), false)
	_label(h, Vector3(0, 2.4, 0), "EXIT", Color(0.4, 1.0, 0.5), 80, true)


# ---------------------------------------------------------------- park & street

func _tree(x: float, z: float, s: float) -> void:
	var h := _holder(x, z, _rng.randf_range(0, 360))
	var trunk := CylinderMesh.new()
	trunk.top_radius = 0.14 * s
	trunk.bottom_radius = 0.2 * s
	trunk.height = 2.2 * s
	trunk.radial_segments = 8
	_mesh_at(h, trunk, Vector3(0, 1.1 * s, 0), _mat("trunk", Color(0.4, 0.27, 0.17)), true)
	_add_collision(Vector3(0.4 * s, 2.2 * s, 0.4 * s), Transform3D(Basis.IDENTITY, Vector3(x, 1.1 * s, z)))
	_mesh_at(h, _sphere(1.15 * s, 1.9 * s), Vector3(0, 2.7 * s, 0), _mat("leaf", Color(0.22, 0.5, 0.22), 0.9), true)
	_mesh_at(h, _sphere(0.8 * s, 1.3 * s), Vector3(0.5 * s, 3.4 * s, 0.2 * s), _mat("leaf2", Color(0.28, 0.58, 0.26), 0.9), true)


## Box hedge, length along local X. 1.25 m tall: blocks bullets.
func _hedge(x: float, z: float, length: float, yaw: float) -> void:
	var h := _holder(x, z, yaw)
	_part(h, Vector3(length, 1.25, 0.75), Vector3(0, 0.625, 0), _mat("hedge", Color(0.2, 0.42, 0.18), 0.95))
	_part(h, Vector3(length + 0.04, 0.12, 0.79), Vector3(0, 1.25, 0), _mat("leaf2", Color(0.28, 0.58, 0.26), 0.9), false, true, false)


func _fountain(x: float, z: float, r: float) -> void:
	var h := _holder(x, z, 0)
	var stone := _mat("stone", Color(0.7, 0.7, 0.68))
	var ring := CylinderMesh.new()
	ring.top_radius = r
	ring.bottom_radius = r
	ring.height = 0.55
	ring.radial_segments = 24
	_mesh_at(h, ring, Vector3(0, 0.275, 0), stone, true)
	var water := CylinderMesh.new()
	water.top_radius = r - 0.15
	water.bottom_radius = r - 0.15
	water.height = 0.04
	water.radial_segments = 24
	_mesh_at(h, water, Vector3(0, 0.56, 0), _glow_mat(Color(0.3, 0.6, 0.95), 0.8, true))
	_add_collision(Vector3(r * 1.6, 0.55, r * 1.6), Transform3D(Basis.IDENTITY, Vector3(x, 0.275, z)))
	_add_box(Vector3(0.6, 1.6, 0.6), Vector3(x, 0.8, z), stone)
	_add_box(Vector3(1.0, 0.1, 1.0), Vector3(x, 1.6, z), stone, false)


## KayKit streetlight + glowing lamp head; `real_light` adds a (shadowless) OmniLight.
func _streetlight(x: float, z: float, yaw: float, real_light: bool) -> void:
	_add_prop("streetlight", x, z, yaw)
	var head := Transform3D(Basis(Vector3.UP, deg_to_rad(yaw)), Vector3(x, 0, z)) * Vector3(-0.95, 4.45, 0)
	var lamp_holder := _holder(head.x, head.z, 0, head.y)
	_mesh_at(lamp_holder, _sphere(0.2), Vector3.ZERO, _glow_mat(Color(1.0, 0.9, 0.65), 2.5, true))
	if real_light and not _headless:
		var l := OmniLight3D.new()
		l.light_color = Color(1.0, 0.88, 0.65)
		l.omni_range = 9.0
		l.light_energy = 2.0
		l.shadow_enabled = false
		l.position = Vector3(head.x, head.y - 0.4, head.z)
		add_child(l)
		_dyn_lights.append([l, 2.0])


func _strip(x0: float, z0: float, x1: float, z1: float, width: float, color: Color) -> void:
	var a := Vector3(x0, 0, z0)
	var b := Vector3(x1, 0, z1)
	var yaw := rad_to_deg(atan2(b.x - a.x, b.z - a.z))
	var h := _holder((x0 + x1) * 0.5, (z0 + z1) * 0.5, yaw)
	_part(h, Vector3(width, 0.012, a.distance_to(b)), Vector3(0, 0.006, 0), _mat("strip_" + color.to_html(), color, 0.95), false, true, false)


func _lane_dashes(x: float, z0: float, z1: float) -> void:
	var z := minf(z0, z1)
	while z < maxf(z0, z1):
		_add_box(Vector3(0.14, 0.014, 1.6), Vector3(x, 0.008, z + 0.8), _mat("paint", Color(0.92, 0.92, 0.85), 0.8), false, true, false)
		z += 3.2


func _crosswalk(x0: float, x1: float, z: float) -> void:
	var x := x0
	while x <= x1:
		_add_box(Vector3(0.5, 0.014, 2.4), Vector3(x, 0.008, z), _mat("paint", Color(0.92, 0.92, 0.85), 0.8), false, true, false)
		x += 0.95


func _exit_gate(x: float, z: float, yaw: float) -> void:
	var h := _holder(x, z, yaw)
	var stone := _mat("stone", Color(0.7, 0.7, 0.68))
	for sx in [-1.7, 1.7]:
		_part(h, Vector3(0.45, 2.8, 0.45), Vector3(sx, 1.4, 0), stone)
	_part(h, Vector3(3.9, 0.4, 0.5), Vector3(0, 2.9, 0), stone, false)
	_label(h, Vector3(0, 3.5, 0), "EXIT", Color(0.4, 1.0, 0.5), 90, true)


# ---------------------------------------------------------------- home & school

func _desks(x0: float, z0: float, cols: int, rows: int, dx: float, dz: float, yaw: float) -> void:
	for c in cols:
		for r in rows:
			var x := x0 + c * dx
			var z := z0 + r * dz
			_add_prop("desk", x, z, yaw)
			var back := Vector3(0, 0, 0.75).rotated(Vector3.UP, deg_to_rad(yaw))
			_add_prop("school_chair", x + back.x, z + back.z, yaw + 180.0)


func _lockers(x: float, z: float, length: float, yaw: float, color: Color) -> void:
	var h := _holder(x, z, yaw)
	_part(h, Vector3(length, 1.7, 0.5), Vector3(0, 0.85, 0), _mat("locker_" + color.to_html(), color, 0.5, 0.4))
	var n := int(length / 0.5)
	for i in n + 1:
		_part(h, Vector3(0.03, 1.66, 0.52), Vector3(-length * 0.5 + i * 0.5, 0.85, 0), _mat("metal_dark", Color(0.3, 0.3, 0.33), 0.4, 0.6), false, true, false)


func _board(x: float, z: float, yaw: float, width: float) -> void:
	var h := _holder(x, z, yaw)
	_part(h, Vector3(width, 1.1, 0.05), Vector3(0, 1.7, 0), _mat("blackboard", Color(0.12, 0.28, 0.2), 0.95), false)
	_part(h, Vector3(width + 0.1, 0.08, 0.1), Vector3(0, 1.12, 0.03), _mat("stall_wood", Color(0.45, 0.3, 0.2)), false)
	_label(h, Vector3(0, 1.75, 0.04), "TEST TODAY!", Color(0.95, 0.95, 0.9), 48, false)


# ---------------------------------------------------------------- text

func _sign(x: float, y: float, z: float, yaw: float, text: String, color: Color) -> void:
	var h := _holder(x, z, yaw, y)
	_label(h, Vector3.ZERO, text, color, 72, false)


func _label(h: Node3D, local_pos: Vector3, text: String, color: Color, size: int, billboard: bool) -> void:
	if _headless:
		return
	var l := Label3D.new()
	l.text = tr(text)
	l.font = UITheme.font()
	l.font_size = size
	l.outline_size = 12
	l.pixel_size = 0.006
	l.modulate = color
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED if billboard else BaseMaterial3D.BILLBOARD_DISABLED
	l.position = local_pos
	h.add_child(l)
	_signs.append(l)


# ================================================================ navigation grid

const NAV_CELL := 0.5
var _astar: AStarGrid2D


## Walkable grid over the play area (0.5 m cells), from the same blocker list used for cover.
func _build_nav() -> void:
	_astar = AStarGrid2D.new()
	_astar.region = Rect2i(0, 0, int(car_width / NAV_CELL), int(car_length / NAV_CELL))
	_astar.cell_size = Vector2(NAV_CELL, NAV_CELL)
	_astar.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	_astar.update()
	for cx in _astar.region.size.x:
		for cz in _astar.region.size.y:
			if not is_point_free(_cell_to_world(Vector2i(cx, cz)), 0.38):
				_astar.set_point_solid(Vector2i(cx, cz), true)


func _cell_to_world(c: Vector2i) -> Vector3:
	return Vector3(-half_w + (c.x + 0.5) * NAV_CELL, 0, -half_l + (c.y + 0.5) * NAV_CELL)


func _world_to_cell(p: Vector3) -> Vector2i:
	var c := Vector2i(int((p.x + half_w) / NAV_CELL), int((p.z + half_l) / NAV_CELL))
	return c.clamp(Vector2i.ZERO, _astar.region.size - Vector2i.ONE)


func _nearest_open(c: Vector2i) -> Vector2i:
	if not _astar.is_point_solid(c):
		return c
	for r in range(1, 6):
		for dx in range(-r, r + 1):
			for dz in range(-r, r + 1):
				var n := (c + Vector2i(dx, dz)).clamp(Vector2i.ZERO, _astar.region.size - Vector2i.ONE)
				if not _astar.is_point_solid(n):
					return n
	return c


## World-space waypoints from a to b (empty if unreachable).
func find_path(a: Vector3, b: Vector3) -> PackedVector3Array:
	var out := PackedVector3Array()
	if _astar == null:
		return out
	var ids := _astar.get_id_path(_nearest_open(_world_to_cell(a)), _nearest_open(_world_to_cell(b)))
	for id in ids:
		out.append(_cell_to_world(id))
	return out
