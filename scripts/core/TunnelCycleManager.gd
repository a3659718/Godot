class_name TunnelCycleManager
extends Node
## Alternates between DAYLIGHT and TUNNEL phases (15s each by default).
## Smoothly tweens the sun, ambient light and background so the car goes pitch black in tunnels.
## Exposes `darkness` (0 = daylight, 1 = pitch black) for AI perception and emits HUD warnings.

signal phase_changed(is_tunnel: bool)
## Emitted once per second during the last `warning_seconds` of a phase.
signal phase_warning(seconds_left: int, entering_tunnel: bool)
## Emitted whenever the blended darkness value changes (0 = daylight, 1 = pitch black).
signal darkness_changed(value: float)

enum Phase { DAYLIGHT, TUNNEL }

@export var daylight_duration: float = 15.0
@export var tunnel_duration: float = 15.0
@export var transition_time: float = 1.2
@export var warning_seconds: int = 3
@export var start_in_tunnel: bool = false
@export var sun_path: NodePath
@export var environment_path: NodePath

@export_group("Daylight Look")
@export var day_sun_energy: float = 1.05
@export var day_ambient_energy: float = 0.5
@export var day_ambient_color: Color = Color(0.78, 0.83, 0.95)
@export var day_background: Color = Color(0.62, 0.78, 0.92)

@export_group("Tunnel Look")
@export var tunnel_sun_energy: float = 0.0
@export var tunnel_ambient_energy: float = 0.04
@export var tunnel_ambient_color: Color = Color(0.25, 0.3, 0.45)
@export var tunnel_background: Color = Color(0.008, 0.008, 0.012)

var phase: Phase = Phase.DAYLIGHT
var time_left: float = 0.0
var darkness: float = 0.0

var _sun: DirectionalLight3D
var _env: Environment
var _tween: Tween
var _last_warning: int = -1
## Online clients follow the server's phase instead of running their own clock.
var remote_controlled: bool = false
## HUD wording for this scene's cycle (tunnel / power cut / nightfall), see LevelDB.CYCLES.
var labels: Dictionary = {"bright": "DAYLIGHT", "dark": "IN TUNNEL", "warn_dark": "ENTERING TUNNEL IN %d",
	"warn_bright": "EXITING TUNNEL IN %d", "dark_banner": "LIGHTS OUT - FLASHLIGHTS ON", "bright_banner": "DAYLIGHT"}


func _ready() -> void:
	add_to_group("tunnel_cycle")
	_sun = get_node_or_null(sun_path) as DirectionalLight3D
	var world_env := get_node_or_null(environment_path) as WorldEnvironment
	if world_env:
		_env = world_env.environment
	_enter_phase(Phase.TUNNEL if start_in_tunnel else Phase.DAYLIGHT, true)


func _process(delta: float) -> void:
	time_left -= delta
	var secs := int(ceil(time_left))
	if secs > 0 and secs <= warning_seconds and secs != _last_warning:
		_last_warning = secs
		phase_warning.emit(secs, phase == Phase.DAYLIGHT)
	if remote_controlled:
		time_left = maxf(time_left, 0.0)
		return
	if time_left <= 0.0:
		_enter_phase(Phase.DAYLIGHT if phase == Phase.TUNNEL else Phase.TUNNEL, false)


func is_tunnel() -> bool:
	return phase == Phase.TUNNEL


func get_phase_duration() -> float:
	return tunnel_duration if phase == Phase.TUNNEL else daylight_duration


## Online clients: apply the server's phase and remaining time.
func set_remote_state(tunnel: bool, remaining: float) -> void:
	remote_controlled = true
	if tunnel != is_tunnel():
		_enter_phase(Phase.TUNNEL if tunnel else Phase.DAYLIGHT, false)
	time_left = remaining


## Debug / scripted events: jump straight into a phase.
func force_phase(tunnel: bool) -> void:
	_enter_phase(Phase.TUNNEL if tunnel else Phase.DAYLIGHT, false)


func _enter_phase(new_phase: Phase, instant: bool) -> void:
	phase = new_phase
	time_left = get_phase_duration()
	_last_warning = -1
	var target := 1.0 if phase == Phase.TUNNEL else 0.0
	if _tween:
		_tween.kill()
	if instant:
		_apply_darkness(target)
	else:
		_tween = create_tween()
		_tween.tween_method(_apply_darkness, darkness, target, transition_time) \
				.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	phase_changed.emit(phase == Phase.TUNNEL)


func _apply_darkness(value: float) -> void:
	darkness = value
	if _sun:
		_sun.light_energy = lerpf(day_sun_energy, tunnel_sun_energy, value)
		_sun.visible = _sun.light_energy > 0.01  # skip the light entirely when off
	if _env:
		_env.ambient_light_energy = lerpf(day_ambient_energy, tunnel_ambient_energy, value)
		_env.ambient_light_color = day_ambient_color.lerp(tunnel_ambient_color, value)
		_env.background_color = day_background.lerp(tunnel_background, value)
		if _env.fog_enabled:
			_env.fog_light_color = Color(0.55, 0.62, 0.72).lerp(Color(0.0, 0.0, 0.0), value)
	darkness_changed.emit(value)
