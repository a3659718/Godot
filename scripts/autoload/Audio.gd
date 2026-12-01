extends Node
## Tiny SFX manager (autoload "Audio"). A fixed pool of AudioStreamPlayers, no runtime allocation.
## Sounds are Kenney CC0 samples (assets/audio). Silent on the dedicated server.

const POOL_SIZE := 14

var _streams: Dictionary = {}
var _players: Array[AudioStreamPlayer] = []
var _cursor: int = 0

# name -> [stream file, base volume dB, base pitch]
const SOUNDS := {
	"shot_pistol": ["blaster", -8.0, 1.0],
	"shot_smg": ["blaster_repeater", -10.0, 1.15],
	"shot_shotgun": ["blaster", -5.0, 0.7],
	"shot_rifle": ["blaster_repeater", -6.0, 0.75],
	"enemy_shot": ["enemy_attack", -10.0, 1.0],
	"hurt": ["enemy_hurt", -6.0, 1.0],
	"death": ["enemy_destroy", -4.0, 1.0],
	"explosion": ["enemy_destroy", 0.0, 0.45],
	"debris": ["break", -4.0, 0.8],
	"pickup": ["coin", -6.0, 1.0],
	"swap": ["weapon_change", -6.0, 1.0],
	"reload": ["weapon_change", -8.0, 1.35],
	"dash": ["walking", -4.0, 1.6],
	"ui": ["coin", -12.0, 1.6],
}


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	if GameState.is_dedicated_server:
		return
	for key in SOUNDS.keys():
		var file: String = SOUNDS[key][0]
		if not _streams.has(file):
			_streams[file] = load("res://assets/audio/%s.ogg" % file)
	for i in POOL_SIZE:
		var p := AudioStreamPlayer.new()
		add_child(p)
		_players.append(p)


func play(sound: String, pitch_jitter: float = 0.06, volume_offset_db: float = 0.0) -> void:
	if _players.is_empty() or not SOUNDS.has(sound):
		return
	var def: Array = SOUNDS[sound]
	var p := _players[_cursor]
	_cursor = (_cursor + 1) % POOL_SIZE
	p.stream = _streams[def[0]]
	p.volume_db = float(def[1]) + volume_offset_db + linear_to_db(maxf(GameState.sfx_volume, 0.001))
	p.pitch_scale = float(def[2]) * (1.0 + randf_range(-pitch_jitter, pitch_jitter))
	p.play()


## Plays a world sound attenuated by distance to the active camera's focus (cheap 2.5D falloff).
func play_at(sound: String, world_pos: Vector3, max_distance: float = 30.0) -> void:
	var vp := get_viewport()
	var cam := vp.get_camera_3d() if vp else null
	if cam == null:
		play(sound)
		return
	var focus := cam.get_parent() as Node3D
	var ref := focus.global_position if focus else cam.global_position
	var d := Vector2(world_pos.x - ref.x, world_pos.z - ref.z).length()
	if d > max_distance:
		return
	play(sound, 0.06, -18.0 * (d / max_distance))
