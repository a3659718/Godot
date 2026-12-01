extends CanvasLayer
## HUD: phase countdown, tunnel warning, health, enemy counter, win/lose + auto restart.
## Labels are only rewritten when their value changes (no per-frame string allocations).

@export var restart_delay: float = 3.0

@onready var phase_label: Label = $PhaseLabel
@onready var warning_label: Label = $WarningLabel
@onready var health_bar: ProgressBar = $HealthBar
@onready var enemy_label: Label = $EnemyLabel
@onready var center_label: Label = $CenterLabel

var _tunnel: TunnelCycleManager
var _player: Player
var _shown_seconds: int = -1
var _enemies_left: int = 0
var _game_over: bool = false
var _warning_tween: Tween


func _ready() -> void:
	warning_label.visible = false
	center_label.visible = false
	var tree := get_tree()

	_tunnel = tree.get_first_node_in_group("tunnel_cycle") as TunnelCycleManager
	if _tunnel:
		_tunnel.phase_changed.connect(_on_phase_changed)
		_tunnel.phase_warning.connect(_on_phase_warning)

	_player = tree.get_first_node_in_group("player") as Player
	if _player:
		_player.health_changed.connect(_on_health_changed)
		_player.died.connect(_on_player_died)
		health_bar.max_value = _player.max_health
		health_bar.value = _player.health

	for node in tree.get_nodes_in_group("enemies"):
		var enemy := node as EnemyAI
		if enemy:
			enemy.died.connect(_on_enemy_died)
			_enemies_left += 1
	_update_enemy_label()


func _process(_delta: float) -> void:
	if _tunnel == null:
		return
	var secs := int(ceil(_tunnel.time_left))
	if secs != _shown_seconds:
		_shown_seconds = secs
		phase_label.text = ("IN TUNNEL  %ds" if _tunnel.is_tunnel() else "DAYLIGHT  %ds") % secs
		phase_label.modulate = Color(0.6, 0.75, 1.0) if _tunnel.is_tunnel() else Color(1, 1, 0.85)


func _on_phase_warning(seconds_left: int, entering_tunnel: bool) -> void:
	warning_label.text = ("ENTERING TUNNEL IN %d" if entering_tunnel else "EXITING TUNNEL IN %d") % seconds_left
	warning_label.visible = true
	warning_label.pivot_offset = warning_label.size * 0.5
	if _warning_tween:
		_warning_tween.kill()
	warning_label.scale = Vector2.ONE * 1.3
	_warning_tween = create_tween()
	_warning_tween.tween_property(warning_label, "scale", Vector2.ONE, 0.3).set_trans(Tween.TRANS_BACK)


func _on_phase_changed(is_tunnel: bool) -> void:
	_shown_seconds = -1
	if _warning_tween:
		_warning_tween.kill()
	warning_label.text = "LIGHTS OUT" if is_tunnel else "DAYLIGHT"
	warning_label.scale = Vector2.ONE
	_warning_tween = create_tween()
	_warning_tween.tween_interval(1.0)
	_warning_tween.tween_callback(warning_label.hide)


func _on_health_changed(current: int, maximum: int) -> void:
	health_bar.max_value = maximum
	health_bar.value = current


func _on_enemy_died(_enemy: EnemyAI) -> void:
	_enemies_left = maxi(_enemies_left - 1, 0)
	_update_enemy_label()
	if _enemies_left == 0:
		_end_game("CAR CLEARED", Color(0.5, 1.0, 0.6))


func _on_player_died() -> void:
	_end_game("YOU'RE DOWN", Color(1.0, 0.35, 0.3))


func _update_enemy_label() -> void:
	enemy_label.text = "HOSTILES: %d" % _enemies_left


func _end_game(text: String, color: Color) -> void:
	if _game_over:
		return
	_game_over = true
	center_label.text = text
	center_label.modulate = color
	center_label.visible = true
	get_tree().create_timer(restart_delay).timeout.connect(get_tree().reload_current_scene)
