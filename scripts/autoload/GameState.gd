extends Node
## Global game state + persistent settings (autoload "GameState").
## Also parses command-line arguments for the dedicated server:
##   godot --headless --path . -- --server [--port 9080] [--map versus_lounge] [--kills 10]

enum Mode { CAMPAIGN, LOCAL_VERSUS, ONLINE, PRACTICE }

const CHARACTERS: PackedStringArray = ["Rogue", "Rogue_Hooded", "Mage", "Knight", "Barbarian",
	"Skeleton_Warrior", "Skeleton_Rogue", "Skeleton_Mage", "Skeleton_Minion"]
## Bot names for practice mode.
const BOT_NAMES: PackedStringArray = ["Ace", "Blaze", "Cobra", "Dash", "Echo", "Fox", "Ghost", "Hawk"]
const DEFAULT_SERVER_URL := "ws://localhost:9080"
const SAVE_PATH := "user://settings.cfg"
const GAME_SCENE := "res://scenes/Game.tscn"
const MENU_SCENE := "res://scenes/MainMenu.tscn"

var mode: Mode = Mode.CAMPAIGN
var level_index: int = 0
var versus_map: String = "versus_lounge"
var kills_to_win: int = 5
var p_characters: PackedStringArray = ["Rogue", "Rogue_Hooded"]

# Settings (persisted)
var player_name: String = "Player"
var server_url: String = DEFAULT_SERVER_URL
var haptics: bool = true
var sfx_volume: float = 0.8
var touch_mode: int = 0  # 0 = auto, 1 = always on, 2 = off
var campaign_unlocked: int = 1
var language: String = "auto"  # auto / en / zh
var quality: int = -1           # -1 auto, 0 low, 1 high
var practice_bots: int = 3
var practice_difficulty: int = 1  # 0 easy, 1 normal, 2 hard
var stage_stars: Dictionary = {}  # stage index -> best stars (1..3)

# Dedicated server
var is_dedicated_server: bool = false
var server_port: int = 9080
var online_kills_to_win: int = 10

# Developer / test flags (command line, after `--`):
#   --start=campaign|versus|online  --level=N  --url=ws://...  --autopilot  --log
var autostart: String = ""
var autopilot: bool = false
var debug_log: bool = false
var start_in_tunnel: bool = false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	load_settings()
	I18n.install()
	apply_language()
	_parse_cmdline()
	_read_url_params()
	apply_language()  # command line may override (--zh)


func _parse_cmdline() -> void:
	var args := OS.get_cmdline_user_args()
	var i := 0
	while i < args.size():
		var a := args[i]
		match a:
			"--server":
				is_dedicated_server = true
			"--port":
				if i + 1 < args.size():
					server_port = int(args[i + 1])
					i += 1
			"--map":
				if i + 1 < args.size():
					versus_map = args[i + 1]
					i += 1
			"--kills":
				if i + 1 < args.size():
					online_kills_to_win = maxi(1, int(args[i + 1]))
					kills_to_win = online_kills_to_win
					i += 1
			"--autopilot":
				autopilot = true
			"--log":
				debug_log = true
			"--tunnel":
				start_in_tunnel = true
			"--zh":
				language = "zh"
			_:
				if a.begins_with("--start="):
					autostart = a.substr(8)
				elif a.begins_with("--level="):
					level_index = int(a.substr(8))
				elif a.begins_with("--url="):
					server_url = a.substr(6)
				elif a.begins_with("--name="):
					player_name = a.substr(7)
				elif a.begins_with("--bots="):
					practice_bots = clampi(int(a.substr(7)), 1, 7)
				elif a.begins_with("--difficulty="):
					practice_difficulty = clampi(int(a.substr(13)), 0, 2)
		i += 1
	# Hosting platforms (Render, Fly, Railway...) pass the port through $PORT.
	if is_dedicated_server and OS.has_environment("PORT"):
		server_port = int(OS.get_environment("PORT"))


## Web builds: allow sharing a link like https://.../?server=wss://my-server.example.com
func _read_url_params() -> void:
	if not OS.has_feature("web"):
		return
	var v: Variant = JavaScriptBridge.eval("new URLSearchParams(window.location.search).get('server') || ''", true)
	if typeof(v) == TYPE_STRING and String(v) != "":
		server_url = String(v)


func wants_touch_controls() -> bool:
	if touch_mode == 1:
		return true
	if touch_mode == 2:
		return false
	# Auto: phones/tablets only (native or mobile browser). Touch-screen laptops keep mouse + keyboard.
	if OS.has_feature("mobile") or OS.has_feature("web_android") or OS.has_feature("web_ios"):
		return true
	return false


## Applies the language setting (auto follows the OS: Chinese for zh_* locales).
func apply_language() -> void:
	var lang := language
	if lang == "auto":
		lang = "zh" if OS.get_locale().begins_with("zh") else "en"
	TranslationServer.set_locale("zh_TW" if lang == "zh" else "en")


## Low quality: no glow/fog, no flashlight shadows, 75% 3D resolution (phones).
func is_low_quality() -> bool:
	if quality == -1:
		return OS.has_feature("mobile") or OS.has_feature("web_android") or OS.has_feature("web_ios")
	return quality == 0


func vibrate(ms: int) -> void:
	if haptics and not is_dedicated_server:
		Input.vibrate_handheld(ms)


# ------------------------------------------------------------------ scene flow

func start_campaign(index: int) -> void:
	mode = Mode.CAMPAIGN
	level_index = clampi(index, 0, LevelDB.CAMPAIGN.size() - 1)
	get_tree().paused = false
	get_tree().change_scene_to_file(GAME_SCENE)


func start_local_versus() -> void:
	mode = Mode.LOCAL_VERSUS
	get_tree().paused = false
	get_tree().change_scene_to_file(GAME_SCENE)


func start_practice() -> void:
	mode = Mode.PRACTICE
	get_tree().paused = false
	get_tree().change_scene_to_file(GAME_SCENE)


func start_online() -> void:
	mode = Mode.ONLINE
	get_tree().paused = false
	get_tree().change_scene_to_file(GAME_SCENE)


func go_to_menu() -> void:
	get_tree().paused = false
	if mode == Mode.ONLINE:
		Net.leave()
	get_tree().change_scene_to_file(MENU_SCENE)


func record_stars(index: int, stars: int) -> void:
	if stars > int(stage_stars.get(index, 0)):
		stage_stars[index] = stars
		save_settings()


func total_stars() -> int:
	var t := 0
	for k in stage_stars:
		t += int(stage_stars[k])
	return t


func unlock_level(index: int) -> void:
	if index + 1 > campaign_unlocked:
		campaign_unlocked = mini(index + 1, LevelDB.CAMPAIGN.size())
		save_settings()


# ------------------------------------------------------------------ persistence

func save_settings() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("player", "name", player_name)
	cfg.set_value("player", "characters", p_characters)
	cfg.set_value("net", "server_url", server_url)
	cfg.set_value("options", "haptics", haptics)
	cfg.set_value("options", "sfx_volume", sfx_volume)
	cfg.set_value("options", "touch_mode", touch_mode)
	cfg.set_value("progress", "campaign_unlocked", campaign_unlocked)
	cfg.set_value("options", "language", language)
	cfg.set_value("options", "quality", quality)
	cfg.set_value("practice", "bots", practice_bots)
	cfg.set_value("practice", "difficulty", practice_difficulty)
	cfg.set_value("practice", "map", versus_map)
	cfg.set_value("progress", "stars", stage_stars)
	cfg.save(SAVE_PATH)


func load_settings() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SAVE_PATH) != OK:
		return
	player_name = cfg.get_value("player", "name", player_name)
	var chars: Variant = cfg.get_value("player", "characters", p_characters)
	if chars is PackedStringArray and (chars as PackedStringArray).size() == 2:
		p_characters = chars
	server_url = cfg.get_value("net", "server_url", server_url)
	haptics = cfg.get_value("options", "haptics", haptics)
	sfx_volume = cfg.get_value("options", "sfx_volume", sfx_volume)
	touch_mode = cfg.get_value("options", "touch_mode", touch_mode)
	campaign_unlocked = cfg.get_value("progress", "campaign_unlocked", campaign_unlocked)
	language = cfg.get_value("options", "language", language)
	quality = cfg.get_value("options", "quality", quality)
	practice_bots = cfg.get_value("practice", "bots", practice_bots)
	practice_difficulty = cfg.get_value("practice", "difficulty", practice_difficulty)
	versus_map = cfg.get_value("practice", "map", versus_map)
	stage_stars = cfg.get_value("progress", "stars", stage_stars)
