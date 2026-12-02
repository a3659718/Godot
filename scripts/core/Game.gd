extends Node3D
## Game orchestrator for all three modes.
##   CAMPAIGN      - one local player vs AI squads, three cars, win = clear the car.
##   LOCAL_VERSUS  - two players on one screen (keyboard / gamepads / split touch), first to N kills.
##   ONLINE        - dedicated server (authoritative) or client (prediction + interpolation).

const RESPAWN_TIME := 2.5
const SNAPSHOT_EVERY := 3          # physics ticks between snapshots (60 Hz / 3 = 20 Hz)
const STRIDE := 16                 # floats per soldier in a snapshot
const BARREL_RESPAWN := 20.0
const MATCH_RESET_DELAY := 6.0
const PLAYER_COLORS: Array[Color] = [Color(0.45, 0.8, 1.0), Color(1.0, 0.55, 0.35), Color(0.6, 1.0, 0.5),
	Color(1.0, 0.85, 0.35), Color(0.85, 0.6, 1.0), Color(1.0, 0.5, 0.8), Color(0.5, 1.0, 0.9), Color(0.9, 0.9, 0.9)]

var mode: int = GameState.Mode.CAMPAIGN
var level: Dictionary = {}
var builder: LevelBuilder
var tunnel: TunnelCycleManager
var pool: BulletPool
var grenade_system: GrenadeSystem
var cam: CameraRig
var hud: GameHUD
var env: Environment
var sun: DirectionalLight3D

var soldiers: Dictionary = {}        # id/slot -> Soldier
var local_soldiers: Array[Soldier] = []
var pickups: Array[Pickup] = []
var barrels: Array[ExplosiveBarrel] = []
var spawn_points: Array[Vector3] = []
var kills_to_win: int = 5
var round_over: bool = false

var _respawns: Array = []            # [Soldier, seconds_left]
var _barrel_respawns: Array = []     # [ExplosiveBarrel, seconds_left]
var _match_reset_t: float = 0.0

# Online
var _is_server: bool = false
var _is_client: bool = false
var _peer_slot: Dictionary = {}
var _slot_peer: Dictionary = {}
var _next_slot: int = 1
var _net_in: Dictionary = {}         # slot -> {seq, move, aim, fire, counters, edges}
var _tick: int = 0
var my_slot: int = -1
var _my_controller: LocalInputController
var _history: Array = []             # [seq, position] of the predicted soldier
var _last_sent_seq: int = -1
var _log_t: float = 0.0
# Campaign objectives
var objective: String = "eliminate"
var _wave: int = 0
var _wave_t: float = 0.0
var _boss: Soldier
var _enemy_seq: int = 0
var _exit_area: Area3D
var _elapsed: float = 0.0


func _ready() -> void:
	mode = GameState.mode
	if mode == GameState.Mode.ONLINE:
		_is_server = Net.is_server()
		_is_client = Net.is_client()
		if not _is_server and not _is_client:
			GameState.go_to_menu.call_deferred()
			return
		Net.game = self
	level = LevelDB.get_level(mode, GameState.level_index, GameState.versus_map)
	_build_world()
	match mode:
		GameState.Mode.CAMPAIGN:
			_start_campaign()
		GameState.Mode.LOCAL_VERSUS:
			_start_local_versus()
		GameState.Mode.PRACTICE:
			_start_practice()
		GameState.Mode.ONLINE:
			if _is_server:
				_start_server()
			else:
				_start_client()


func _exit_tree() -> void:
	if Net.game == self:
		Net.game = null


# ================================================================ world

func _build_world() -> void:
	env = Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.62, 0.78, 0.92)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.85, 0.88, 0.95)
	env.ambient_light_energy = 0.5
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.glow_enabled = not GameState.is_low_quality()
	env.glow_intensity = 0.7
	env.glow_bloom = 0.05
	env.glow_hdr_threshold = 1.0
	env.fog_enabled = true
	env.fog_light_color = Color(0.55, 0.62, 0.72)
	env.fog_density = 0.0025
	if GameState.is_low_quality():
		env.fog_enabled = false
		get_viewport().scaling_3d_scale = 0.75
	var we := WorldEnvironment.new()
	we.name = "WorldEnvironment"
	we.environment = env
	add_child(we)

	sun = DirectionalLight3D.new()
	sun.name = "Sun"
	sun.rotation_degrees = Vector3(-55, 30, 0)
	sun.light_energy = 1.05
	sun.shadow_enabled = false
	add_child(sun)

	tunnel = TunnelCycleManager.new()
	tunnel.name = "TunnelCycleManager"
	tunnel.sun_path = NodePath("../Sun")
	tunnel.environment_path = NodePath("../WorldEnvironment")
	tunnel.remote_controlled = _is_client
	tunnel.start_in_tunnel = GameState.start_in_tunnel
	_configure_cycle(tunnel)
	add_child(tunnel)

	builder = LevelBuilder.new()
	builder.name = "Level"
	add_child(builder)
	builder.build(level)
	tunnel.darkness_changed.connect(builder.set_darkness)
	builder.set_darkness(tunnel.darkness)
	tunnel.phase_changed.connect(_on_phase_changed)

	pool = BulletPool.new()
	pool.name = "BulletPool"
	add_child(pool)
	pool.hit_confirmed.connect(_on_hit_confirmed)

	grenade_system = GrenadeSystem.new()
	grenade_system.name = "GrenadeSystem"
	add_child(grenade_system)
	grenade_system.exploded.connect(_on_exploded)

	cam = CameraRig.new()
	cam.name = "CameraRig"
	add_child(cam)
	cam.z_limits = Vector2(-builder.half_l + 6.0, builder.half_l - 6.0)
	if String(level.get("kind", "train")) != "train":
		# Wide scenes: follow the player sideways too, and pull the camera back a little.
		cam.lateral_follow = 1.0
		cam.x_limits = Vector2(-maxf(builder.half_w - 4.0, 0.0), maxf(builder.half_w - 4.0, 0.0))
		cam.camera_offset = Vector3(8.5, 13.5, 0.0)
		cam.refresh_offset()

	hud = GameHUD.new()
	hud.name = "HUD"
	add_child(hud)
	hud.setup(self, tunnel)
	if GameState.is_dedicated_server:
		hud.visible = false

	for sp in level.get("player_spawns", []):
		spawn_points.append(free_pos(float(sp[0]), float(sp[1])))

	var authority := not _is_client
	var i := 0
	for b in level.get("barrels", []):
		var barrel := ExplosiveBarrel.new()
		barrel.barrel_index = i
		barrel.authority = authority
		barrel.position = Vector3(float(b[0]), 0, float(b[1]))
		add_child(barrel)
		barrel.destroyed.connect(_on_barrel_destroyed)
		barrels.append(barrel)
		i += 1
	i = 0
	for p in level.get("pickups", []):
		var pk := Pickup.new()
		pk.pickup_type = p[0]
		pk.pickup_index = i
		pk.authority = authority
		pk.respawn_time = 18.0 if level.get("respawn_pickups", false) else float(level.get("pickup_respawn", 0.0))
		pk.position = free_pos(float(p[1]), float(p[2]), 0.3)
		add_child(pk)
		pk.picked.connect(_on_pickup_picked)
		pk.state_changed.connect(_on_pickup_state)
		pickups.append(pk)
		i += 1


func _spawn_soldier(cfg: Dictionary, pos: Vector3) -> Soldier:
	var s := Soldier.new()
	s.configure(cfg)
	s.name = "Soldier_%d" % int(cfg.get("id", 0))
	s.position = pos
	add_child(s)
	soldiers[s.soldier_id] = s
	s.died.connect(_on_soldier_died)
	s.damaged.connect(_on_soldier_damaged)
	if _is_server:
		s.fired.connect(_server_on_fired)
		s.grenade_thrown.connect(_server_on_grenade)
	s.set_flashlight(tunnel.is_tunnel())
	return s


func _attach_local_controller(s: Soldier, scheme: int, joypad: int, touch_layout: int) -> LocalInputController:
	var c := LocalInputController.new()
	c.soldier = s
	c.scheme = scheme
	c.joypad = joypad
	if touch_layout >= 0 and GameState.wants_touch_controls():
		var t := hud.add_touch(touch_layout)
		t.set_meta("soldier", s)
		c.touch = t
		c.use_mouse = false
	else:
		c.use_mouse = scheme != LocalInputController.Scheme.VERSUS_P2
	s.add_child(c)
	local_soldiers.append(s)
	return c


# ================================================================ campaign

func _start_campaign() -> void:
	var pads := Input.get_connected_joypads()
	var p := _spawn_soldier({"id": 1, "team": 0, "name": "You", "character": GameState.p_characters[0],
		"is_player": true, "is_local": true, "label_color": PLAYER_COLORS[0]}, spawn_points[0])
	_attach_local_controller(p, LocalInputController.Scheme.SOLO, pads[0] if pads.size() > 0 else -1,
		TouchControls.Layout.TWIN_STICK)
	hud.add_player_panel(p, false)
	objective = String(level.get("objective", "eliminate"))
	for e in level.get("enemies", []):
		_spawn_enemy(e)
	if objective == "waves":
		_wave = 0
		for e in level.get("waves", [[]])[0]:
			_spawn_enemy(e)
	if objective == "exit":
		_make_exit_zone(level.get("exit", [0.0, -builder.half_l + 2.0]))
	var targets: Array[Node3D] = [p]
	cam.set_targets(targets)
	hud.show_banner(level.get("title", ""), level.get("subtitle", ""))
	_update_objective()


func _spawn_enemy(e: Array) -> Soldier:
	var def: Dictionary = LevelDB.ENEMIES.get(e[0], LevelDB.ENEMIES["grunt_pistol"])
	var s := _spawn_soldier({"id": 100 + _enemy_seq, "team": 1, "name": def.get("name", e[0]), "character": def["character"],
		"is_player": false, "hp": def["hp"], "armor": def["armor"], "speed": def["speed"],
		"weapon": def["weapon"], "grenades": def["grenades"], "damage_scale": def.get("damage_scale", 0.4),
		"scale": def.get("scale", 1.0)}, free_pos(float(e[1]), float(e[2])))
	_enemy_seq += 1
	s.aim_yaw = randf_range(-PI, PI)
	if def.has("tint"):
		s.visual.set_tint(def["tint"])
	var brain := AIBrain.new()
	brain.soldier = s
	brain.aim_time = def["aim_time"]
	brain.day_range = def["range"]
	s.add_child(brain)
	if e[0] == "boss":
		_boss = s
	return s


## Nudges a hand-placed position out of any prop/wall it overlaps (spiral search).
func free_pos(x: float, z: float, margin: float = 0.45) -> Vector3:
	var p := Vector3(x, 0, z)
	if builder.is_point_free(p, margin):
		return p
	for ring in range(1, 9):
		var r := ring * 0.35
		for k in 12:
			var a := TAU * k / 12.0
			var q := p + Vector3(cos(a) * r, 0, sin(a) * r)
			if builder.is_point_free(q, margin):
				return q
	return p


func _configure_cycle(t: TunnelCycleManager) -> void:
	var cycle: String = level.get("cycle", "tunnel")
	t.labels = LevelDB.CYCLES.get(cycle, LevelDB.CYCLES["tunnel"])
	var preset: String = level.get("lighting", "train")
	var L: Dictionary = LevelDB.LIGHTING.get(preset, {})
	if L.is_empty():
		return
	t.day_sun_energy = L.get("day_sun", t.day_sun_energy)
	t.day_ambient_energy = L.get("day_ambient", t.day_ambient_energy)
	t.day_ambient_color = L.get("day_ambient_color", t.day_ambient_color)
	t.day_background = L.get("day_bg", t.day_background)
	t.tunnel_ambient_energy = L.get("dark_ambient", t.tunnel_ambient_energy)
	t.tunnel_ambient_color = L.get("dark_ambient_color", t.tunnel_ambient_color)
	t.tunnel_background = L.get("dark_bg", t.tunnel_background)
	env.fog_density = 0.001 if String(level.get("kind", "train")) == "indoor" else 0.002
	env.glow_hdr_threshold = 1.4  # lots of small emissive props: keep bloom subtle
	env.glow_intensity = 0.5


func _make_exit_zone(xz: Array) -> void:
	_exit_area = Area3D.new()
	_exit_area.add_to_group("exit_zone")
	_exit_area.collision_layer = 0
	_exit_area.collision_mask = Soldier.LAYER_PLAYERS
	_exit_area.position = Vector3(float(xz[0]), 0, float(xz[1]))
	var cs := CollisionShape3D.new()
	var cyl := CylinderShape3D.new()
	cyl.radius = 1.4
	cyl.height = 2.0
	cs.shape = cyl
	cs.position.y = 1.0
	_exit_area.add_child(cs)
	var ring := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 1.25
	torus.outer_radius = 1.45
	ring.mesh = torus
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = Color(0.3, 1.0, 0.45)
	ring.material_override = m
	ring.scale = Vector3(1, 0.15, 1)
	ring.position.y = 0.05
	_exit_area.add_child(ring)
	var beam := MeshInstance3D.new()
	var bm := CylinderMesh.new()
	bm.top_radius = 1.3
	bm.bottom_radius = 1.3
	bm.height = 3.0
	beam.mesh = bm
	var bmat := StandardMaterial3D.new()
	bmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	bmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	bmat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	bmat.albedo_color = Color(0.2, 1.0, 0.4, 0.18)
	beam.material_override = bmat
	beam.position.y = 1.5
	beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_exit_area.add_child(beam)
	add_child(_exit_area)
	_exit_area.body_entered.connect(_on_exit_entered)


func _on_exit_entered(b: Node3D) -> void:
	var s := b as Soldier
	if s and s.is_local and not s.is_dead and not round_over:
		_campaign_won()


func _enemies_left() -> int:
	var n := 0
	for s: Soldier in soldiers.values():
		if not s.is_player and not s.is_dead:
			n += 1
	return n


func _update_objective() -> void:
	if mode != GameState.Mode.CAMPAIGN:
		return
	match objective:
		"waves":
			var total: int = level.get("waves", []).size()
			hud.set_objective(tr("WAVE %d / %d   -   HOSTILES: %d") % [mini(_wave + 1, total), total, _enemies_left()])
		"exit":
			hud.set_objective(tr("REACH THE EXIT   (hostiles: %d)") % _enemies_left())
		"boss":
			if _boss and not _boss.is_dead:
				hud.set_objective(tr("BOSS  %d / %d HP   -   ESCORTS: %d") % [_boss.health, _boss.max_health, _enemies_left() - 1])
			else:
				hud.set_objective("BOSS DOWN")
		_:
			hud.set_objective(tr("HOSTILES: %d") % _enemies_left())


func _campaign_won() -> void:
	_dbg("CAMPAIGN WON level %d" % GameState.level_index)
	round_over = true
	GameState.unlock_level(GameState.level_index + 1)
	var me: Soldier = local_soldiers[0]
	me.cheer = true
	# Stars: 1 for clearing, +1 for finishing with at least half health, +1 for beating the par time.
	var par: float = level.get("par", 120.0)
	var hp_ratio := float(me.health) / float(me.max_health)
	var stars := 1 + int(hp_ratio >= 0.5) + int(_elapsed <= par)
	GameState.record_stars(GameState.level_index, stars)
	var star_text := "*".repeat(stars) + "-".repeat(3 - stars)
	var last := GameState.level_index >= LevelDB.CAMPAIGN.size() - 1
	var buttons: Array = []
	if not last:
		buttons.append(["Next Stage", func() -> void: GameState.start_campaign(GameState.level_index + 1)])
	buttons.append(["Replay", func() -> void: GameState.start_campaign(GameState.level_index)])
	buttons.append(["Main Menu", GameState.go_to_menu])
	var secs := int(_elapsed)
	var detail := tr("Stars  [ %s ]     Time %d:%02d (par %d:%02d)     HP %d%%") % [star_text, secs / 60, secs % 60,
		int(par) / 60, int(par) % 60, int(hp_ratio * 100.0)]
	_dbg("STARS %d time=%d hp=%d%%" % [stars, secs, int(hp_ratio * 100.0)])
	hud.show_end("ALL STAGES CLEARED!" if last else "STAGE CLEAR", detail, Color(0.5, 1.0, 0.6), buttons)


func _campaign_lost() -> void:
	_dbg("CAMPAIGN LOST level %d" % GameState.level_index)
	round_over = true
	hud.show_end("YOU'RE DOWN", "Use cover, flank, and wait for them to peek.", Color(1, 0.35, 0.3),
		[["Retry", func() -> void: GameState.start_campaign(GameState.level_index)], ["Main Menu", GameState.go_to_menu]])


# ================================================================ local versus

func _start_local_versus() -> void:
	kills_to_win = GameState.kills_to_win
	var pads := Input.get_connected_joypads()
	var p1_pad := -1
	var p2_pad := -1
	if pads.size() >= 2:
		p1_pad = pads[0]
		p2_pad = pads[1]
	elif pads.size() == 1:
		p2_pad = pads[0]
	var p1 := _spawn_soldier({"id": 1, "team": 1, "name": "P1", "character": GameState.p_characters[0],
		"is_player": true, "is_local": true, "label_color": PLAYER_COLORS[0]}, spawn_points[0])
	var p2 := _spawn_soldier({"id": 2, "team": 2, "name": "P2", "character": GameState.p_characters[1],
		"is_player": true, "is_local": true, "label_color": PLAYER_COLORS[1]}, spawn_points[1])
	p2.aim_yaw = PI
	_attach_local_controller(p1, LocalInputController.Scheme.VERSUS_P1, p1_pad, TouchControls.Layout.VERSUS_LEFT)
	_attach_local_controller(p2, LocalInputController.Scheme.VERSUS_P2, p2_pad, TouchControls.Layout.VERSUS_RIGHT)
	hud.add_player_panel(p1, false)
	hud.add_player_panel(p2, true)
	var targets: Array[Node3D] = [p1, p2]
	cam.set_targets(targets)
	hud.show_banner("VERSUS", tr("First to %d kills wins") % kills_to_win)
	_update_scoreboard()


func _update_scoreboard() -> void:
	if mode == GameState.Mode.CAMPAIGN:
		return
	var list: Array = soldiers.values().filter(func(s: Soldier) -> bool: return s.is_player)
	list.sort_custom(func(a: Soldier, b: Soldier) -> bool: return a.kills > b.kills)
	var parts := PackedStringArray()
	for s: Soldier in list.slice(0, 4):
		parts.append("%s %d" % [_shown_name(s), s.kills])
	hud.set_scoreboard("   |   ".join(parts) + "   " + (tr("(first to %d)") % kills_to_win))


func _round_won(winner: Soldier) -> void:
	_dbg("ROUND WON by %s" % winner.display_name)
	round_over = true
	winner.cheer = true
	if mode == GameState.Mode.LOCAL_VERSUS or mode == GameState.Mode.PRACTICE:
		var again := GameState.start_practice if mode == GameState.Mode.PRACTICE else GameState.start_local_versus
		hud.show_end(tr("%s WINS!") % tr(winner.display_name), tr("Final score - first to %d kills") % kills_to_win, winner.label_color,
			[["Rematch", again], ["Main Menu", GameState.go_to_menu]])
	elif _is_server:
		Net.s_match.rpc(true, winner.soldier_id)
		_match_reset_t = MATCH_RESET_DELAY


# ================================================================ practice vs bots

const DIFFICULTY := [
	{"aim_time": 0.95, "damage_scale": 0.3, "spread": 7.0, "range": 12.0, "hp": 80},
	{"aim_time": 0.6, "damage_scale": 0.45, "spread": 3.5, "range": 16.0, "hp": 100},
	{"aim_time": 0.32, "damage_scale": 0.65, "spread": 1.0, "range": 20.0, "hp": 100},
]
const BOT_TINTS: Array[Color] = [Color(1.0, 0.3, 0.3), Color(0.3, 0.6, 1.0), Color(0.4, 1.0, 0.4), Color(1.0, 0.85, 0.2),
	Color(0.85, 0.4, 1.0), Color(1.0, 0.55, 0.2), Color(0.3, 1.0, 0.95)]


## Free-for-all against computer players on a versus map. Bots hunt, pick up items and respawn.
func _start_practice() -> void:
	kills_to_win = GameState.kills_to_win
	_add_random_spawns(8)
	var pads := Input.get_connected_joypads()
	var p := _spawn_soldier({"id": 1, "team": 1, "name": "You", "character": GameState.p_characters[0],
		"is_player": true, "is_local": true, "label_color": PLAYER_COLORS[0]}, spawn_points[0])
	_attach_local_controller(p, LocalInputController.Scheme.SOLO, pads[0] if pads.size() > 0 else -1,
		TouchControls.Layout.TWIN_STICK)
	hud.add_player_panel(p, false)
	var diff: Dictionary = DIFFICULTY[clampi(GameState.practice_difficulty, 0, 2)]
	var pool := Array(GameState.CHARACTERS)
	pool.erase(GameState.p_characters[0])
	pool.shuffle()
	for i in clampi(GameState.practice_bots, 1, 7):
		var bot_id := 2 + i
		var pos := spawn_points[(i + 1) % spawn_points.size()]
		var b := _spawn_soldier({"id": bot_id, "team": bot_id, "name": GameState.BOT_NAMES[i % GameState.BOT_NAMES.size()],
			"character": pool[i % pool.size()], "is_player": true, "is_local": false, "hp": diff["hp"],
			"damage_scale": diff["damage_scale"], "label_color": PLAYER_COLORS[(i + 1) % PLAYER_COLORS.size()]}, free_pos(pos.x, pos.z))
		if i >= pool.size():
			b.visual.set_tint(BOT_TINTS[i % BOT_TINTS.size()])
		var brain := AIBrain.new()
		brain.soldier = b
		brain.hunt = true
		brain.aim_time = diff["aim_time"]
		brain.extra_spread = diff["spread"]
		brain.day_range = diff["range"]
		brain.view_cos = cos(deg_to_rad(100.0))
		b.add_child(brain)
	var targets: Array[Node3D] = [p]
	cam.set_targets(targets)
	hud.show_banner("PRACTICE", tr("First to %d kills wins") % kills_to_win)
	_update_scoreboard()


## Extra random spawn points on free floor so up to 8 fighters never start on top of each other.
func _add_random_spawns(count: int) -> void:
	var tries := 0
	while count > 0 and tries < 300:
		tries += 1
		var p := Vector3(randf_range(-builder.half_w + 1.0, builder.half_w - 1.0), 0, randf_range(-builder.half_l + 1.5, builder.half_l - 1.5))
		if builder.is_point_free(p, 0.6):
			spawn_points.append(p)
			count -= 1


## Display name in the current language (enemy keys like "grunt_smg" get a readable name).
func _shown_name(s: Soldier) -> String:
	if s == null:
		return "?"
	var key := s.display_name
	var t := tr(key)
	return t if t != key else key.replace("_", " ").capitalize() if key.contains("_") else key


# ---------------------------------------------------------------- floating damage numbers

var _dmg_labels: Array[Label3D] = []
var _dmg_cursor: int = 0


func _damage_number(pos: Vector3, amount: int, on_me: bool) -> void:
	if GameState.is_dedicated_server or amount <= 0:
		return
	if _dmg_labels.is_empty():
		for i in 14:
			var l := Label3D.new()
			l.font = UITheme.font()
			l.font_size = 46
			l.outline_size = 10
			l.pixel_size = 0.006
			l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
			l.no_depth_test = true
			l.visible = false
			add_child(l)
			_dmg_labels.append(l)
	var l := _dmg_labels[_dmg_cursor]
	_dmg_cursor = (_dmg_cursor + 1) % _dmg_labels.size()
	l.text = str(amount)
	l.modulate = Color(1.0, 0.35, 0.3) if on_me else Color(1.0, 0.95, 0.6)
	l.position = pos + Vector3(randf_range(-0.3, 0.3), 0, randf_range(-0.3, 0.3))
	l.visible = true
	var tw := l.create_tween()
	tw.set_parallel(true)
	tw.tween_property(l, "position:y", l.position.y + 1.0, 0.7)
	tw.tween_property(l, "modulate:a", 0.0, 0.7).set_delay(0.25)
	tw.chain().tween_callback(l.hide)


# ================================================================ shared events

func _on_soldier_died(s: Soldier, killer_id: int) -> void:
	if _is_client:
		return
	var killer: Soldier = soldiers.get(killer_id)
	if killer and killer != s and not round_over:
		killer.kills += 1
	var killer_name: String = _shown_name(killer) if killer and killer != s else tr("the train")
	_dbg("KILL %s -> %s" % [killer_name, s.display_name])
	if mode == GameState.Mode.CAMPAIGN:
		if s.is_player:
			hud.push_killfeed("You were taken down", Color(1, 0.4, 0.3))
			if not round_over:
				_campaign_lost()
		else:
			hud.push_killfeed(tr("%s down") % _shown_name(s), Color(0.8, 0.9, 1.0))
			_update_objective()
			if round_over:
				return
			match objective:
				"boss":
					if s == _boss:
						_campaign_won()
				"exit":
					pass  # only reaching the exit wins
				"waves":
					if _enemies_left() == 0:
						if _wave + 1 < level.get("waves", []).size():
							_wave_t = 2.5
						else:
							_campaign_won()
				_:
					if _enemies_left() == 0:
						_campaign_won()
		return
	hud.push_killfeed("%s  >  %s" % [killer_name, _shown_name(s)], killer.label_color if killer else Color.WHITE)
	if _is_server:
		Net.s_kill.rpc(killer_id, s.soldier_id)
	_update_scoreboard()
	if killer and killer.kills >= kills_to_win and not round_over:
		_round_won(killer)
	elif not round_over:
		_respawns.append([s, RESPAWN_TIME])


func _on_soldier_damaged(s: Soldier, amount: int, attacker_id: int) -> void:
	_damage_number(s.global_position + Vector3(0, 2.0 * s.body_scale, 0), amount, s.is_local)
	if s.is_local:
		hud.pulse_damage(amount)
		cam.add_shake(0.3)
	if _is_server:
		Net.s_hit.rpc(s.soldier_id, attacker_id)


func _on_hit_confirmed(shooter_id: int, target: Node, killed: bool) -> void:
	var shooter: Soldier = soldiers.get(shooter_id)
	if shooter and shooter.is_local and target is Node3D:
		hud.show_hitmarker((target as Node3D).global_position + Vector3(0, 1.2, 0), killed)


func _on_exploded(pos: Vector3, radius: float) -> void:
	for s in local_soldiers:
		if is_instance_valid(s) and s.global_position.distance_to(pos) < radius * 3.0:
			cam.add_shake(0.6)
			GameState.vibrate(120)
			break
	if _is_server:
		Net.s_explode.rpc(pos, radius)


func _on_phase_changed(is_tunnel: bool) -> void:
	for s: Soldier in soldiers.values():
		s.set_flashlight(is_tunnel)


func _on_pickup_picked(_p: Pickup, s: Soldier) -> void:
	_dbg("PICKUP %s by %s" % [_p.pickup_type, s.display_name])
	if s.is_local:
		Audio.play("pickup")


func _on_pickup_state(p: Pickup, active: bool) -> void:
	if _is_server:
		Net.s_pickup.rpc(p.pickup_index, active)


func _on_barrel_destroyed(b: ExplosiveBarrel, _attacker_id: int) -> void:
	if _is_client:
		return
	if level.get("respawn_pickups", false):
		_barrel_respawns.append([b, BARREL_RESPAWN])
	if _is_server:
		Net.s_barrel.rpc(b.barrel_index, true)


func _pick_spawn(for_soldier: Soldier) -> Vector3:
	var best := spawn_points[0]
	var best_score := -INF
	for sp in spawn_points:
		var nearest := INF
		for s: Soldier in soldiers.values():
			if s == for_soldier or s.is_dead or not s.is_player:
				continue
			nearest = minf(nearest, s.global_position.distance_to(sp))
		var score := nearest + randf() * 2.0
		if score > best_score:
			best_score = score
			best = sp
	return best


func _process(delta: float) -> void:
	_elapsed += delta
	if _wave_t > 0.0 and not round_over:
		_wave_t -= delta
		if _wave_t <= 0.0:
			_wave += 1
			for e in level.get("waves", [])[_wave]:
				_spawn_enemy(e)
			hud.show_banner(tr("WAVE %d") % (_wave + 1), "More of them are coming!")
			_dbg("WAVE %d" % (_wave + 1))
			_update_objective()
	if objective == "boss" and _boss and not round_over and Engine.get_process_frames() % 10 == 0:
		_update_objective()
	if GameState.debug_log:
		_log_t -= delta
		if _log_t <= 0.0:
			_log_t = 2.0
			_log_status()
	var i := _respawns.size() - 1
	while i >= 0:
		_respawns[i][1] -= delta
		if _respawns[i][1] <= 0.0:
			var s: Soldier = _respawns[i][0]
			_respawns.remove_at(i)
			if is_instance_valid(s) and not round_over:
				var pos := _pick_spawn(s)
				s.respawn(pos)
				s.set_flashlight(tunnel.is_tunnel())
				if _is_server:
					Net.s_respawn.rpc(s.soldier_id, pos)
		i -= 1
	i = _barrel_respawns.size() - 1
	while i >= 0:
		_barrel_respawns[i][1] -= delta
		if _barrel_respawns[i][1] <= 0.0:
			var b: ExplosiveBarrel = _barrel_respawns[i][0]
			_barrel_respawns.remove_at(i)
			b.set_broken(false)
			if _is_server:
				Net.s_barrel.rpc(b.barrel_index, false)
		i -= 1
	if _is_server and _match_reset_t > 0.0:
		_match_reset_t -= delta
		if _match_reset_t <= 0.0:
			_server_reset_match()


func _log_status() -> void:
	var parts := PackedStringArray()
	for s: Soldier in soldiers.values():
		var st := ""
		for c in s.get_children():
			if c is AIBrain:
				st = ":" + AIBrain.State.keys()[(c as AIBrain).state].substr(0, 5)
		parts.append("%s%s[%s%d hp%d k%d w%d]" % [s.display_name.left(8), st, "X" if s.is_dead else "", s.soldier_id, s.health, s.kills, s.current_weapon_index()])
	print("[t=%5.1f %s dark=%.2f bullets=%d] %s" % [_elapsed, "TUNNEL" if tunnel.is_tunnel() else "DAY", tunnel.darkness,
		pool.get_active_count(), " ".join(parts)])


func _dbg(msg: String) -> void:
	if GameState.debug_log:
		print("[t=%5.1f] %s" % [_elapsed, msg])


# ================================================================ online: server

func _start_server() -> void:
	kills_to_win = GameState.online_kills_to_win
	print("[server] map=%s kills_to_win=%d" % [level.get("id", ""), kills_to_win])


func server_on_join(peer: int, player_name: String, character: String) -> void:
	if _peer_slot.has(peer):
		return
	var slot := _next_slot
	_next_slot += 1
	_peer_slot[peer] = slot
	_slot_peer[slot] = peer
	player_name = player_name.strip_edges().left(16)
	if player_name == "":
		player_name = "Player%d" % slot
	if not GameState.CHARACTERS.has(character):
		character = GameState.CHARACTERS[0]
	var pos := _pick_spawn(null)
	var s := _spawn_soldier({"id": slot, "team": slot, "name": player_name, "character": character,
		"is_player": true, "is_local": false, "role": Soldier.Role.AUTHORITY,
		"label_color": PLAYER_COLORS[(slot - 1) % PLAYER_COLORS.size()]}, pos)
	_net_in[slot] = {"seq": 0, "move": Vector3.ZERO, "aim": Vector3.ZERO, "fire": false,
		"counters": PackedInt32Array([0, 0, 0, 0]), "edges": 0}
	Net.s_welcome.rpc_id(peer, slot, String(level.get("id", "")), kills_to_win)
	for o: Soldier in soldiers.values():
		Net.s_spawn.rpc_id(peer, o.soldier_id, o.display_name, o.character, o.global_position)
	for p in _peer_slot.keys():
		if p != peer:
			Net.s_spawn.rpc_id(p, slot, s.display_name, s.character, pos)
	for pk in pickups:
		if not pk.active:
			Net.s_pickup.rpc_id(peer, pk.pickup_index, false)
	for b in barrels:
		if b.is_dead:
			Net.s_barrel.rpc_id(peer, b.barrel_index, true)
	print("[server] %s joined as slot %d (%d players)" % [player_name, slot, _peer_slot.size()])
	_update_scoreboard()


func server_on_leave(peer: int) -> void:
	if not _peer_slot.has(peer):
		return
	var slot: int = _peer_slot[peer]
	_peer_slot.erase(peer)
	_slot_peer.erase(slot)
	_net_in.erase(slot)
	var s: Soldier = soldiers.get(slot)
	if s:
		soldiers.erase(slot)
		for r in _respawns:
			if r[0] == s:
				_respawns.erase(r)
				break
		s.queue_free()
	Net.s_despawn.rpc(slot)
	print("[server] slot %d left (%d players)" % [slot, _peer_slot.size()])


func server_on_input(peer: int, seq: int, move: Vector2, aim: Vector2, fire: bool, counters: PackedInt32Array) -> void:
	if not _peer_slot.has(peer):
		return
	var inp: Dictionary = _net_in[_peer_slot[peer]]
	if seq <= int(inp["seq"]) or counters.size() != 4:
		return
	inp["seq"] = seq
	inp["move"] = Vector3(move.x, 0, move.y).limit_length(1.0)
	var a := Vector3(aim.x, 0, aim.y)
	inp["aim"] = a.normalized() if a.length_squared() > 0.0001 else Vector3.ZERO
	inp["fire"] = fire
	var old: PackedInt32Array = inp["counters"]
	var edges: int = inp["edges"]
	for i in 4:
		if counters[i] != old[i]:
			edges |= 1 << i
	inp["edges"] = edges
	inp["counters"] = counters


func _physics_process(_delta: float) -> void:
	if _is_server:
		_server_tick()
	elif _is_client:
		_client_tick()


func _server_tick() -> void:
	for slot in _net_in.keys():
		var s: Soldier = soldiers.get(slot)
		if s == null:
			continue
		var inp: Dictionary = _net_in[slot]
		s.intent.move = inp["move"]
		s.intent.aim = inp["aim"]
		s.intent.fire = inp["fire"] and not round_over
		var e: int = inp["edges"]
		if e != 0:
			s.intent.grenade = s.intent.grenade or (e & 1) != 0
			s.intent.dash = s.intent.dash or (e & 2) != 0
			s.intent.reload = s.intent.reload or (e & 4) != 0
			s.intent.swap = s.intent.swap or (e & 8) != 0
			inp["edges"] = 0
		s.last_input_seq = inp["seq"]
	_tick += 1
	if _tick % SNAPSHOT_EVERY != 0 or _peer_slot.is_empty():
		return
	var list: Array = soldiers.values()
	var data := PackedFloat32Array()
	data.resize(3 + list.size() * STRIDE)
	data[0] = 1.0 if tunnel.is_tunnel() else 0.0
	data[1] = tunnel.time_left
	data[2] = list.size()
	var k := 3
	for s: Soldier in list:
		data[k] = s.soldier_id
		data[k + 1] = s.global_position.x
		data[k + 2] = s.global_position.y
		data[k + 3] = s.global_position.z
		data[k + 4] = s.aim_yaw
		data[k + 5] = Vector2(s.velocity.x, s.velocity.z).length()
		data[k + 6] = s.get_net_flags()
		data[k + 7] = s.health
		data[k + 8] = s.armor
		data[k + 9] = s.current_weapon_index()
		data[k + 10] = s.current_mag()
		data[k + 11] = s.current_reserve()
		data[k + 12] = s.grenades
		data[k + 13] = s.kills
		data[k + 14] = s.deaths
		data[k + 15] = s.last_input_seq
		k += STRIDE
	Net.s_snapshot.rpc(data)


func _server_on_fired(s: Soldier, origin: Vector3, dir: Vector3, weapon: int, rng_seed: int) -> void:
	var owner_peer: int = _slot_peer.get(s.soldier_id, -1)
	for p in _peer_slot.keys():
		if p != owner_peer:
			Net.s_shot.rpc_id(p, s.soldier_id, origin, dir, weapon, rng_seed)


func _server_on_grenade(_s: Soldier, origin: Vector3, velocity: Vector3) -> void:
	Net.s_grenade.rpc(origin, velocity)


func _server_reset_match() -> void:
	round_over = false
	_respawns.clear()
	for s: Soldier in soldiers.values():
		s.kills = 0
		s.deaths = 0
		var pos := _pick_spawn(s)
		s.respawn(pos)
		Net.s_respawn.rpc(s.soldier_id, pos)
	Net.s_match.rpc(false, 0)
	_update_scoreboard()


# ================================================================ online: client

func _start_client() -> void:
	hud.set_status("Joining match...")
	Net.server_disconnected.connect(_on_lost_connection)
	Net.c_join.rpc_id(1, GameState.player_name, GameState.p_characters[0])


func _on_lost_connection() -> void:
	hud.show_end("DISCONNECTED", "Lost connection to the server.", Color(1, 0.4, 0.3), [["Main Menu", GameState.go_to_menu]])


func client_on_welcome(slot: int, map_id: String, kills: int) -> void:
	my_slot = slot
	kills_to_win = kills
	if map_id != String(level.get("id", "")):
		push_warning("Server map %s differs from local map %s" % [map_id, level.get("id", "")])
	hud.set_status("")


func client_on_spawn(slot: int, player_name: String, character: String, pos: Vector3) -> void:
	if soldiers.has(slot):
		return
	var mine := slot == my_slot
	var s := _spawn_soldier({"id": slot, "team": slot, "name": player_name, "character": character,
		"is_player": true, "is_local": mine, "role": Soldier.Role.PREDICTED if mine else Soldier.Role.PUPPET,
		"label_color": PLAYER_COLORS[(slot - 1) % PLAYER_COLORS.size()]}, pos)
	if mine:
		var pads := Input.get_connected_joypads()
		_my_controller = _attach_local_controller(s, LocalInputController.Scheme.SOLO,
			pads[0] if pads.size() > 0 else -1, TouchControls.Layout.TWIN_STICK)
		hud.add_player_panel(s, false)
		var targets: Array[Node3D] = [s]
		cam.set_targets(targets)
		hud.show_banner("ONLINE DEATHMATCH", tr("First to %d kills") % kills_to_win)
	_update_scoreboard()


func client_on_despawn(slot: int) -> void:
	var s: Soldier = soldiers.get(slot)
	if s:
		soldiers.erase(slot)
		hud.push_killfeed(tr("%s left") % s.display_name, Color(0.7, 0.7, 0.7))
		s.queue_free()
	_update_scoreboard()


func _client_tick() -> void:
	var me: Soldier = soldiers.get(my_slot)
	if me == null or _my_controller == null:
		return
	if _last_sent_seq >= 0:
		_history.append([_last_sent_seq, me.global_position])
		if _history.size() > 180:
			_history.pop_front()
	var i := me.intent
	_last_sent_seq = _my_controller.input_seq
	Net.c_input.rpc_id(1, _last_sent_seq, Vector2(i.move.x, i.move.z), Vector2(i.aim.x, i.aim.z),
		i.fire, _my_controller.action_counters)


func client_on_snapshot(data: PackedFloat32Array) -> void:
	if data.size() < 3:
		return
	tunnel.set_remote_state(data[0] > 0.5, data[1])
	var n := int(data[2])
	var changed := false
	for k in n:
		var b := 3 + k * STRIDE
		if b + STRIDE > data.size():
			break
		var s: Soldier = soldiers.get(int(data[b]))
		if s == null:
			continue
		var pos := Vector3(data[b + 1], data[b + 2], data[b + 3])
		var kills_before := s.kills
		s.apply_net_state(pos, data[b + 4], data[b + 5], int(data[b + 6]), int(data[b + 7]), int(data[b + 8]),
			int(data[b + 9]), int(data[b + 10]), int(data[b + 11]), int(data[b + 12]), int(data[b + 13]), int(data[b + 14]))
		changed = changed or kills_before != s.kills
		if s.soldier_id == my_slot and not s.is_dead:
			_reconcile(s, pos, int(data[b + 15]))
	if changed:
		_update_scoreboard()


## Server-acknowledged position + the movement we predicted since that input = where we should be.
func _reconcile(s: Soldier, server_pos: Vector3, acked_seq: int) -> void:
	var idx := -1
	for j in _history.size():
		if int(_history[j][0]) == acked_seq:
			idx = j
			break
	if idx == -1:
		s.reconcile(server_pos)
		return
	var predicted_then: Vector3 = _history[idx][1]
	var target := server_pos + (s.global_position - predicted_then)
	s.reconcile(target)
	_history = _history.slice(idx + 1)


func client_on_shot(slot: int, origin: Vector3, dir: Vector3, weapon: int, rng_seed: int) -> void:
	var s: Soldier = soldiers.get(slot)
	if s and slot != my_slot:
		s.shoot_pellets(origin, dir, weapon, rng_seed, true)


func client_on_hit(victim: int, attacker: int) -> void:
	var v: Soldier = soldiers.get(victim)
	if v == null:
		return
	v.play_hit_feedback()
	if v.is_local:
		hud.pulse_damage(15)
		cam.add_shake(0.3)
	if attacker == my_slot and victim != my_slot:
		hud.show_hitmarker(v.global_position + Vector3(0, 1.2, 0), false)


func client_on_kill(killer: int, victim: int) -> void:
	_dbg("[client] KILL %d -> %d" % [killer, victim])
	var k: Soldier = soldiers.get(killer)
	var v: Soldier = soldiers.get(victim)
	var vn := v.display_name if v else "?"
	var kn := k.display_name if k and k != v else tr("the train")
	hud.push_killfeed("%s  >  %s" % [kn, vn], k.label_color if k else Color.WHITE)
	if v and not v.is_dead:
		v.die(killer)


func client_on_respawn(slot: int, pos: Vector3) -> void:
	var s: Soldier = soldiers.get(slot)
	if s:
		s.respawn(pos)
		s.set_flashlight(tunnel.is_tunnel())
		if slot == my_slot:
			_history.clear()


func client_on_pickup(index: int, active: bool) -> void:
	if index >= 0 and index < pickups.size():
		pickups[index].set_active(active)


func client_on_barrel(index: int, broken: bool) -> void:
	if index >= 0 and index < barrels.size():
		barrels[index].set_broken(broken)


func client_on_grenade(origin: Vector3, velocity: Vector3) -> void:
	grenade_system.throw_grenade(origin, velocity, -1, -1, true)


func client_on_explode(pos: Vector3, radius: float) -> void:
	grenade_system.explode(pos, radius, 0, -1, -1, false)


func client_on_match(over: bool, winner: int) -> void:
	_dbg("[client] MATCH over=%s winner=%d" % [over, winner])
	if over:
		var w: Soldier = soldiers.get(winner)
		var wn := w.display_name if w else "?"
		if w:
			w.cheer = true
		hud.show_end(tr("%s WINS!") % wn, "Next round starts in a few seconds...", w.label_color if w else Color.WHITE,
			[["Main Menu", GameState.go_to_menu]])
	else:
		for s: Soldier in soldiers.values():
			s.cheer = false
		hud.hide_end()
		_update_scoreboard()
